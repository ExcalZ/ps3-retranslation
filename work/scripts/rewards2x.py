"""Fight the first battle on two builds and compare the XP and meseta gained.

    python work/scripts/rewards2x.py ps3en.bin ps3en_2x.bin

Both runs use the same inputs, so they meet the same enemies. The battle totals
($80/$84 of the context at $FFFFD280) and the party's gains are recorded; the
second build's must be exactly twice the first's, and each member's XP gain the
stock split (total / living members, rounded up), doubled.
"""
import sys, os; sys.path.insert(0, 'tools')
from ps3emu import *

STATS, MESETA, MEMBERS = 0xFFFFC080, 0xFFFFC040, 0xFFFFD026
XP_TOTAL, MES_TOTAL = 0xFFFFD300, 0xFFFFD304


def long(em, addr):
    return int.from_bytes(em.read(addr, 4), 'big')


def party(em):
    n = em.word(MEMBERS) + 1
    return [long(em, STATS + k * 0x80 + 0x3A) for k in range(n)]


def fight(rom, tag):
    with PS3(rom) as em:
        boot_to_field(em); em.frames(120)
        inv = (2).to_bytes(2, 'big') + (0x8000 | (10 << 4) | 2).to_bytes(2, 'big')   # Steel Swd, right hand
        em.write(0xFFFFDE80, inv)
        em.write(0xFFFFC080 + 0x36, (200).to_bytes(2, 'big'))   # Kein's attack: one round
        teleport(em, 0x00, 1744, 312, facing=0x3818)
        for _ in range(300):
            em.frames(1)
            if em.word(0xFFFFD022) == 0:
                break
        em.frames(120)
        em.write(0xFFFFC03F, b'\x00')                          # the encounter timer
        for _ in range(60):
            em.write(0xFFFFD004, bytes([em.byte(0xFFFFD004) | 0x02]))
            em.frames(2)
            if em.word(0xFFFFD022) == 0x232:
                break
        else:
            sys.exit('%s: no battle' % tag)
        em.frames(90)
        xp0, mes0 = party(em), long(em, MESETA)
        totals = (0, 0)
        for i in range(3000):
            em.write(STATS + 0x32, (30).to_bytes(2, 'big'))    # Kein cannot fall: this tests the rewards
            if em.word(0xFFFFD284) == 0x24:                # the main grid: top-left (Auto), go
                em.press('U'); em.frames(20); em.press('L'); em.frames(20); em.press('C'); em.frames(30)
            else:
                em.press('C', hold=2, release=10)
            t = (long(em, XP_TOTAL), long(em, MES_TOTAL))
            if t[0] or t[1]:
                totals = t
            if em.word(0xFFFFD022) != 0x232:
                break
        else:
            sys.exit('%s: the battle never ended' % tag)
        print('%s: left the battle for map %X' % (tag, em.word(0xFFFFD022)), flush=True)
        em.frames(60)
        em.shot('work/analysis/rw_%s.png' % tag)
        alive = sum(1 for k in range(em.word(MEMBERS) + 1) if em.word(STATS + k * 0x80 + 0x32))
        gains = [b - a for a, b in zip(xp0, party(em))]
        mes = long(em, MESETA) - mes0
        print('%s: totals XP %d meseta %d; living %s; XP gains %s; meseta gain %d'
              % (tag, totals[0], totals[1], alive, gains, mes), flush=True)
        return totals, alive, gains, mes


fails = []
def check(ok, what):
    if not ok:
        fails.append(what); print('FAIL', what, flush=True)


std = fight(sys.argv[1], 'std')
dbl = fight(sys.argv[2], '2x')
(tx, tm), alive, gains, mes = std
(dx, dm), alive2, gains2, mes2 = dbl
check(tx > 0 and tm > 0, 'the standard battle gave XP and meseta')
check((dx, dm) == (2 * tx, 2 * tm), '2x totals are twice the standard ones')
check(mes == tm and mes2 == dm, 'meseta gained equals the battle total')
share = -(-tx // max(alive, 1))
check(all(g in (0, share) for g in gains), 'standard XP share is total / living, rounded up')
check(all(g in (0, 2 * share) for g in gains2) and any(gains2), '2x XP share is twice the standard share')
print('%d failures' % len(fails))
sys.exit(1 if fails else 0)
