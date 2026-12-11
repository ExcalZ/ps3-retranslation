; 2x XP and meseta from battles (option double_rewards).

; Called from the enemy loader in place of its reward sums (a1 = the enemy's
; data record, a6 = $FFFFD280): add twice the record's XP ($16) and meseta
; ($18) to the battle totals at $80(a6) and $84(a6). The victory message reads
; those totals, so it shows the doubled amounts.
Rewards_Add:
	moveq	#0, d4
	move.w	$16(a1), d4
	add.l	d4, d4
	add.l	d4, $80(a6)
	move.w	$18(a1), d4
	add.l	d4, d4
	add.l	d4, $84(a6)
	rts

; Called from the victory routine in place of its XP split (d0 = living party
; members, upper word clear). Divide the stock total - half the doubled one,
; exact because every addend was doubled - so the 16-bit quotient cannot
; overflow where the stock game's does not, round up as the stock game does,
; then double each member's share. Out: d0 = share; d1 is scratch.
Rewards_XPShare:
	move.l	$80(a6), d1
	lsr.l	#1, d1
	divu.w	d0, d1
	move.w	d1, d0
	swap	d1
	tst.w	d1
	beq.s	+
	addq.w	#1, d0
+
	add.l	d0, d0
	rts
