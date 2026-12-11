"""The weapon and armor shops' equip preview (shop_equip_compare, ext/shopequip.asm).

A five-member party in different gear (a one-hander in either hand, a two-hander, a
shield, empty hands); each shop's list is walked item by item and every member's mark is
checked against a model of the Equip screen's rules (loc_976E); at "Who will carry it?"
every member's Attack/Defense/Speed now and with the item is checked. Then: B back to
Buy/Sell (the window is gone), a purchase (the window comes back with the list), the
sell path and the item shop (no window), and the field after leaving.
Screenshots: work/analysis/se_*.png.

    python work/scripts/shopequip.py [rom]
"""
import os
import sys
sys.path.insert(0, 'tools')
from ps3emu import *

ROM = sys.argv[1] if len(sys.argv) > 1 else 'ps3en.bin'
OUT = 'work/analysis'
PLANE = 0xFFFF2000
STATS = 0xFFFFC080
INVEN = 0xFFFFDE80
TILE = 0x3EE                   # right, up, down
rom = open(ROM, 'rb').read()
INV = listing_address('InventoryData')
fails = []


def item(off):
    r = rom[INV + off:INV + off + 16]
    return dict(atk=r[8], df=r[9], spd=r[10], mask=r[13], where=r[14])


def items_where(where, stat=None):
    out = []
    for off in range(0, 0x1000, 16):
        try:
            it = item(off)
        except IndexError:
            break
        if it['where'] == where and (stat is None or it[stat]):
            out.append(off)
    return out


def check(cond, what):
    if not cond:
        fails.append(what)
        print('FAIL', what, flush=True)


def shot(em, name):
    em.shot(os.path.join(OUT, 'se_%s.png' % name))


def cell(em, row, col):
    return em.word(PLANE + row * 0x80 + col * 2)


def number(em, row, col):
    s = ''
    for c in range(col, col + 3):
        t = cell(em, row, c) & 0x7FF
        if t == 0x1F:
            s += ' '
        elif 1 <= t <= 10:
            s += str(t - 1)
        else:
            return 'tile %03X' % t
    return s.strip()


class Member:
    def __init__(self, em, k):
        r = em.read(STATS + k * 0x80, 0x80)
        self.k = k
        self.id = r[0x3E]
        self.atk = int.from_bytes(r[0x36:0x38], 'big')
        self.df = int.from_bytes(r[0x38:0x3A], 'big')
        self.spd = r[0x24]
        inv = em.read(INVEN + k * 0x20, 0x20)
        n = int.from_bytes(inv[:2], 'big') // 2
        self.inv = [int.from_bytes(inv[2 + 2 * i:4 + 2 * i], 'big') for i in range(n)]

    def held(self, slot):
        for w in self.inv:
            if w & 0x8000 and w & 0xF == slot:
                return item(w & 0xFF0)
        return None

    def simulate(self, off, kind):
        it = item(off)
        if not it['where'] or not it['mask'] & self.id:
            return None
        a, d, s = self.atk, self.df, self.spd

        def take(slot):
            nonlocal a, d, s
            h = self.held(slot)
            if h:
                a -= h['atk']; d -= h['df']; s = (s - h['spd']) & 0xFF
        w = it['where']
        if w == 8:
            take(self.hand(kind)); take(0xC)
        elif w == 0xC:
            take(2); take(4); take(0xC)
        else:
            take((w >> 1) - 2)
        return a + it['atk'], d + it['df'], (s + it['spd']) & 0xFF

    def hand(self, kind):
        stat = 'atk' if kind == 1 else 'df'
        order = (2, 4) if kind == 1 else (4, 2)
        for strict in (True, False):
            best = None
            for h in order:
                held = self.held(h) or self.held(0xC)
                if held is None:
                    v = 0
                else:
                    if strict and (held['atk'] != 0) != (kind == 1):
                        continue
                    v = held[stat]
                if best is None or v < best[0]:
                    best = (v, h)
            if best:
                return best[1]
        return 2


def leave(em):
    while em.word(0xFFFFD022) != 0x5A:
        em.press('B', hold=2, release=60)
    em.frames(60)


def enter(em, kind, stock):
    em.write(0xFFFFD02A, bytes([kind, 0]))
    em.write(0xFFFFD006, bytes([em.byte(0xFFFFD006) | 0x10]))
    while em.word(0xFFFFD022) != 0x222 + kind * 2:
        em.frames(1)
    em.write(0xFFFFD068, b''.join(o.to_bytes(2, 'big') for o in stock) + b'\xFF\xFF')
    em.frames(60)


def window_empty(em):
    return all(cell(em, r, c) == 0 for r in range(12, 20) for c in range(2, 11))




def routine(em):
    return em.word(0xFFFFD284)


def check_marks(em, kind, stock, party, tag):
    top = 16 - (len(party) - 1)
    check(cell(em, top, 2) == 0x9099 and cell(em, 19, 10) == 0x8899, '%s: party window frame at row %d' % (tag, top))
    for i, off in enumerate(stock):
        for m in party:
            sim = m.simulate(off, kind)
            if sim is None:
                want = 0x1F
            else:
                now, new = (m.atk, sim[0]) if kind == 1 else (m.df, sim[1])
                want = TILE + (0 if new == now else 1 if new > now else 2)
            got = cell(em, top + 2 + m.k, 4) & 0x7FF
            check(got == want, '%s item %d (%03X) member %d: mark %03X, want %03X' % (tag, i, off, m.k, got, want))
        if i < len(stock) - 1:
            em.press('D'); em.frames(12)


def check_compare(em, kind, off, party, tag):
    check(cell(em, 12, 2) == 0x9099 and cell(em, 19, 10) == 0x8899, '%s: comparison frame' % tag)
    for m in party:
        sim = m.simulate(off, kind)
        for row, now, j in ((14, m.atk, 0), (16, m.df, 1), (18, m.spd, 2)):
            got_now = number(em, row, 3)
            got_new = number(em, row, 7)
            arrow = cell(em, row, 6) & 0x7FF
            want_new = '' if sim is None else str(sim[j])
            check(got_now == str(now), '%s member %d row %d: now %r, want %d' % (tag, m.k, row, got_now, now))
            check(got_new == want_new, '%s member %d row %d: with %r, want %r' % (tag, m.k, row, got_new, want_new))
            check(arrow == (0x1F if sim is None else TILE), '%s member %d row %d: arrow %03X' % (tag, m.k, row, arrow))
        if m.k < len(party) - 1:
            em.press('D'); em.frames(12)


def shop_round(em, kind, stock, label):
    party = [Member(em, k) for k in range(em.word(0xFFFFD026) + 1)]
    enter(em, kind, stock)
    check(window_empty(em), '%s: no window at the greeting' % label)
    em.press('C'); em.frames(90)                         # Buy
    check(routine(em) == 0x3C, '%s: buy list takes input (routine %X)' % (label, routine(em)))
    shot(em, label + '_list')
    check_marks(em, kind, stock, party, label)
    shot(em, label + '_list_last')
    em.press('U'); em.frames(12)                         # back one item (wraps if needed)
    chosen = stock[len(stock) - 2]
    em.press('C'); em.frames(90)                         # Who will carry it?
    check(routine(em) == 0x5C, '%s: Who? takes input (routine %X)' % (label, routine(em)))
    shot(em, label + '_who')
    check_compare(em, kind, chosen, party, label)
    shot(em, label + '_who_last')
    em.press('B'); em.frames(150)                        # back to Buy/Sell
    check(window_empty(em), '%s: window gone after B at Who?' % label)
    shot(em, label + '_back')
    return party


with PS3(ROM) as em:
    boot_to_field(em)
    em.write(0xFFFFC040, (500000).to_bytes(4, 'big'))
    em.write(0xFFFFD026, (4).to_bytes(2, 'big'))        # all five records the boot sets up
    one = items_where(8, 'atk')
    two = items_where(0xC)
    shields = [o for o in items_where(8) if item(o)['df'] and not item(o)['atk']]
    feet = items_where(0x14)
    print('one-handed', [hex(o) for o in one[:6]], 'two-handed', [hex(o) for o in two[:3]],
          'shields', [hex(o) for o in shields[:3]], flush=True)
    # gear: 0 a weapon right and a shield left, 1 a two-hander, 2 nothing in hands,
    # 3 a shield right and a weapon left, 4 as the boot left it
    def give(k, words):
        inv = em.read(INVEN + k * 0x20, 0x20)
        n = int.from_bytes(inv[:2], 'big') // 2
        cur = [int.from_bytes(inv[2 + 2 * i:4 + 2 * i], 'big') for i in range(n)]
        cur = [w for w in cur if not (w & 0x8000 and w & 0xF in (2, 4, 0xC))]
        cur += words
        em.write(INVEN + k * 0x20, (2 * len(cur)).to_bytes(2, 'big') + b''.join(w.to_bytes(2, 'big') for w in cur))
    give(0, [0x8002 | 0x080, 0x8004 | shields[0]])         # Short Sword right, a shield left
    give(1, [0x800C | two[0]])
    give(2, [])
    give(3, [0x8002 | shields[0], 0x8004 | one[1]])
    weapons = [0x130, 0x080, 0x990, 0x2B0, two[1] if len(two) > 1 else two[0]]
    armor = [0x480, 0x550, 0x660, 0x8D0, feet[0] if feet else 0x480]
    em.frames(10)

    shop_round(em, 1, weapons, 'weapon')
    leave(em)
    shop_round(em, 2, armor, 'armor')

    # a purchase: the window returns with the list
    em.press('C'); em.frames(90)                         # Buy, in the armor shop
    em.press('C'); em.frames(90)                         # the first item
    em.press('C'); em.frames(150)                        # the first member carries it
    def until(want, key, tries, what):
        for _ in range(tries):
            if routine(em) == want:
                em.frames(30)
                return
            if key:
                em.press(key)
            em.frames(60)
        sys.exit('never reached %s (routine %X)' % (what, routine(em)))
    until(0x88, 'C', 12, '"anything else?"')         # through "Thank you"
    shot(em, 'after_buy')
    check(window_empty(em), 'no window at "anything else?" after a purchase')
    em.press('C'); em.frames(60)                         # Yes
    until(0x1C, None, 10, 'Buy/Sell')
    check(window_empty(em), 'no window at Buy/Sell after a purchase')
    em.press('C'); em.frames(60)                         # Buy
    until(0x3C, None, 10, 'the buy list again')
    shot(em, 'buy_again')
    check(cell(em, 12, 2) == 0x9099 and not number(em, 14, 3).isdigit(),   # party rows hold marks, not numbers
          'the party window (not the comparison) back with the list after a purchase')
    until(0x1C, 'B', 10, 'Buy/Sell')
    check(window_empty(em), 'no window at Buy/Sell')
    # sell: no window
    em.press('D'); em.frames(20); em.press('C'); em.frames(120)
    shot(em, 'sell_who')
    check(window_empty(em), 'no window while selling (who)')
    em.press('C'); em.frames(120)
    shot(em, 'sell_list')
    check(window_empty(em), 'no window while selling (list)')
    leave(em)
    # the item shop: no window
    enter(em, 0, [0x000, 0x010, 0x030, 0x060])
    em.press('C'); em.frames(90)
    shot(em, 'item_list')
    check(window_empty(em), 'no window in the item shop')
    em.press('C'); em.frames(90)
    check(window_empty(em), 'no window in the item shop (who)')
    leave(em)
    shot(em, 'field')

print('%d failures' % len(fails))
sys.exit(1 if fails else 0)
