; =============================================================================
; shop_equip_compare: the weapon and armor shops show who can equip the item
; under the buy list's cursor, and how it would change their stats (as in the
; Phantasy Star II retranslation, after Phantasy Star IV's shops).
;
; The window sits under the shopkeeper's portrait, as wide as it (columns
; 2-10), its bottom border on row 19 just above the dialogue box. While the
; buy list is up it shows "Can equip" and one row per party member, with a
; mark before the name: up, the item would raise the shop's stat (Attack in
; the weapon shop, Defense in the armor shop); right, it would leave it as it
; is; down, it would lower it; no mark, the member cannot equip the item.
; Once an item is chosen and "Who will carry it?" lists the party, the same
; place shows Attack, Defense and Speed for the member under that list's
; cursor, now and with the item on (the "with" numbers are blank for one who
; cannot equip it), in the Equip screen's label-over-number style.
;
; The item replaces what the Equip screen would take off for it (loc_976E):
; the same body slot, a two-handed weapon both hands. A one-handed item is
; compared in a hand that holds nothing or the shop's kind of thing (a weapon
; - an item with an Attack value - in the weapon shop, anything else in the
; armor shop), the one holding the least of the shop's stat, the right hand
; first in the weapon shop and the left in the armor shop; if neither hand
; qualifies, in either. A hand under a two-handed weapon holds that weapon.
;
; Nothing here is a stock window: the store's routines never see it. Each
; frame after them (SH_Loop), SH_Frame decides from the screen what should be
; up - the "Who?" list's corner cell in the plane A buffer, else the buy
; list's, while buying ($22(a6) = 0, the Buy/Sell choice) - and draws the
; window straight into the plane A buffer and VRAM: neither stock window
; reaches columns 0-11 below row 11, and their opening and closing animations
; only touch their own columns. The labels, the title and the names are pooled
; proportional lines (VWFShop_Table, ext/vwf.asm) rendered into a scratch
; buffer and copied; the numbers are the stock fixed digits (loc_FF7E).
; =============================================================================
	if shop_equip_compare
	if vwf_shop==0
	error "shop_equip_compare needs vwf_shop (its labels and names are pooled lines)"
	endif

SH_COL		= 2			; the left border column (the portrait's)
SH_W		= 9			; cells, borders included: as wide as the portrait
SH_BOTTOM	= 19			; the bottom border row (the dialogue box's top is row 20)
SH_CMP_TOP	= 12			; the comparison's top border (eight rows)
SH_PLANE	= $FFFF2000		; plane A buffer, $80 bytes a row
SH_VRAM		= $C000			; plane A
SH_LIST_CORNER	= SH_PLANE+(6<<7)+(19*2)	; the buy list's top-left corner (loc_3DB34)
SH_WHO_CORNER	= SH_PLANE+(6<<7)+(12*2)	; the "Who?" list's (loc_3DB04)
SH_KIND		= $FFFFD02A		; high byte: 0 item, 1 weapon, 2 armor shop (loc_3DDB8)
SH_STOCK	= $FFFFD068		; the shop's items: InventoryData offsets, $FFFF at the end
SH_ROUT_LIST	= $3C			; game_general_routine: the buy list takes input (loc_AA44)
SH_ROUT_WHO	= $5C			; "Who will carry it?" takes input (loc_AD76)
SH_ROUT_BOUGHT	= $68			; from here the purchase, "Thank you", "anything else?"
SH_TILE		= $3EE			; the marks: right, up, down (after the pool lines, ext/vwf.asm)
SH_TILE_VDP	= SH_TILE*$20

; ---------------------------------------------------------------------------
; Store_MainLoop's tail (the hook replaces "bsr.w ProcessStoreRoutines /
; bra.s Store_MainLoop"): the store's routine, then the window. d0 = the
; routine; the previous one is kept in RAM, not on the stack, so a routine
; sees the stack as the stock loop leaves it.
; ---------------------------------------------------------------------------
SH_Loop:
	move.w	d0, (SH_Prev).w
	jsr	(ProcessStoreRoutines).l
	bsr.s	SH_Frame
	jmp	(Store_MainLoop).l

SH_Frame:
	movem.l	d0-d7/a0-a5, -(sp)
	tst.w	(SH_Prev).w
	bne.s	+
	clr.w	(SH_State).w		; routine 0: a new visit, a fresh screen
+
	tst.w	(game_general_routine).w
	bmi.s	SHF_end			; leaving the store
	bsr.w	SH_Wanted		; d7
	move.w	(SH_State).w, d6
	cmp.w	d6, d7
	beq.s	SHF_same
	tst.w	d6
	beq.s	+
	bsr.w	SH_Clear		; the other window comes off first
+
	move.w	d7, (SH_State).w
	subq.w	#1, d7
	bmi.s	SHF_end
	bne.s	+
	bsr.w	SH_OpenParty
	bra.s	SHF_end
+
	bsr.w	SH_OpenCompare
	bra.s	SHF_end
SHF_same:
	subq.w	#1, d7
	bmi.s	SHF_end
	bne.s	+
	bsr.w	SH_UpdateParty
	bra.s	SHF_end
+
	bsr.w	SH_UpdateCompare
SHF_end:
	movem.l	(sp)+, d0-d7/a0-a5
	rts

; d7 = the window wanted: 0 none, 1 the party, 2 the comparison.
SH_Wanted:
	moveq	#0, d7
	move.b	(SH_KIND).w, d0
	subq.b	#1, d0
	cmpi.b	#1, d0
	bhi.s	+			; not the weapon or armor shop
	tst.b	$22(a6)
	bne.s	+			; selling
	cmpi.w	#SH_ROUT_BOUGHT, (game_general_routine).w
	bhs.s	+			; bought: the Who list lingers, but no window
	moveq	#2, d7
	tst.w	(SH_WHO_CORNER).l
	bne.s	+
	moveq	#1, d7
	tst.w	(SH_LIST_CORNER).l
	bne.s	+
	moveq	#0, d7
+
	rts

; ---------------------------------------------------------------------------
; The party window: "Can equip", then a row a member - the mark (column 4),
; the name (columns 5-8). As tall as the party; its bottom stays on row 19.
; ---------------------------------------------------------------------------
SH_OpenParty:
	bsr.w	SH_LoadMarks
	moveq	#7, d1
	lea	(SH_Title).l, a0
	lea	(SH_TEXT).w, a1
	bsr.w	SH_Render
	bsr.w	SH_Members		; d7 = members - 1
	moveq	#SH_BOTTOM-3, d0
	sub.w	d7, d0
	move.w	d0, (SH_Top).w		; border, title, the members, border
	bsr.w	SH_DrawFrame
	addq.w	#1, d0
	bsr.w	SH_RowPtr
	addq.w	#2, a0			; past the border
	lea	(SH_TEXT+$10).w, a1	; the title's glyph row
	moveq	#7, d1
	bsr.w	SH_Copy
	moveq	#0, d3
SHOP_name:
	move.w	d3, d1
	lsl.w	#7, d1
	lea	(char_stats+$27).w, a0	; the member's name, as the "Who?" list draws it
	adda.w	d1, a0
	move.w	d3, d1
	lsl.w	#5, d1
	lea	(SH_TEXT+SH_NAMES).w, a1
	adda.w	d1, a1
	moveq	#4, d1
	bsr.w	SH_Render
	move.w	(SH_Top).w, d0
	addq.w	#2, d0
	add.w	d3, d0
	bsr.w	SH_RowPtr
	addq.w	#6, a0			; columns 5-8
	lea	$10(a1), a1
	moveq	#4, d1
	bsr.w	SH_Copy
	addq.w	#1, d3
	cmp.w	d7, d3
	bls.s	SHOP_name
	move.w	#$FFFF, (SH_Item).w	; the marks are all drawn now
	bsr.s	SH_UpdateParty
	bra.w	SH_Flush

; The marks, for the item under the list's cursor (while the list does not
; take input, for the one last shown: the list's cursor is only kept in $D(a6)
; while it does).
SH_UpdateParty:
	cmpi.w	#SH_ROUT_LIST, (game_general_routine).w
	bne.s	SHUP_kept
	moveq	#0, d1
	move.b	$D(a6), d1
	cmp.w	(shop_item_num).w, d1
	bcc.s	SHUP_kept
	add.w	d1, d1
	lea	(SH_STOCK).w, a0
	move.w	(a0,d1.w), d0
	bra.s	SHUP_item
SHUP_kept:
	move.w	(SH_Item).w, d0
	cmpi.w	#$FFFF, d0
	bne.s	SHUP_item
	move.w	(SH_STOCK).w, d0	; the list's first item: its cursor starts there
SHUP_item:
	cmp.w	(SH_Item).w, d0
	beq.s	SHUP_end
	move.w	d0, (SH_Item).w
	bsr.w	SH_Members
	moveq	#0, d3
SHUP_member:
	move.w	(SH_Item).w, d0		; (d0 is the row below)
	bsr.w	SH_Simulate		; d2 = 0 if d3 cannot equip it, d4 Attack, d5 Defense with it
	move.w	#$801F, d1		; no mark
	tst.w	d2
	beq.s	SHUP_put
	move.w	$36(a1), d6		; Attack now
	cmpi.b	#2, (SH_KIND).w
	bne.s	+
	move.w	$38(a1), d6		; Defense
	move.w	d5, d4
+
	move.w	#$8000|SH_TILE, d1	; right: the same
	cmp.w	d6, d4
	beq.s	SHUP_put
	bgt.s	+
	addq.w	#1, d1			; down
+
	addq.w	#1, d1			; up (or, from up, down)
SHUP_put:
	move.w	(SH_Top).w, d0
	addq.w	#2, d0
	add.w	d3, d0
	bsr.w	SH_RowPtr
	move.w	d1, 4(a0)		; column 4
	addq.w	#1, d3
	cmp.w	d7, d3
	bls.s	SHUP_member
	bra.w	SH_Flush
SHUP_end:
	rts

; ---------------------------------------------------------------------------
; The comparison: rows 12-19, the Equip screen's "Attack / Defense / Speed"
; (menus#015) over the numbers: now (columns 3-5), the arrow, with the item
; (7-9).
; ---------------------------------------------------------------------------
SH_OpenCompare:
	bsr.w	SH_LoadMarks
	moveq	#7, d1
	lea	(loc_1F7F2+4).l, a0	; "Attack{BR}{BR}Defense{BR}{BR}Speed": lines 0, 2, 4
	lea	(SH_TEXT+SH_LABELS).w, a1
	bsr.w	SH_Render
	moveq	#SH_CMP_TOP, d0
	move.w	d0, (SH_Top).w
	bsr.w	SH_DrawFrame
	lea	(SH_TEXT+SH_LABELS+$10).w, a1
	moveq	#3-1, d3
-
	addq.w	#1, d0
	bsr.w	SH_RowPtr
	addq.w	#2, a0
	moveq	#7, d1
	bsr.w	SH_Copy
	lea	$40(a1), a1		; two lines on
	addq.w	#1, d0			; past the numbers' row
	dbf	d3, -
	move.w	#$FFFF, (SH_Key).w
	bsr.s	SH_UpdateCompare
	bra.w	SH_Flush

; For the member under the "Who?" cursor (while that list takes input; else the
; one last shown, at first the first) and the item chosen ($1C(a6)).
SH_UpdateCompare:
	move.w	(SH_Member).w, d3
	cmpi.w	#SH_ROUT_WHO, (game_general_routine).w
	bne.s	+
	moveq	#0, d3
	move.b	$D(a6), d3
+
	bsr.w	SH_Members
	cmp.w	d7, d3
	bls.s	+
	moveq	#0, d3
+
	move.w	$1C(a6), d0
	move.w	d3, d1
	ror.w	#4, d1
	or.w	d0, d1			; item offsets are below $1000
	cmp.w	(SH_Key).w, d1
	beq.s	SHUC_end
	move.w	d1, (SH_Key).w
	move.w	d3, (SH_Member).w
	bsr.w	SH_Simulate
	move.w	d2, d7
	moveq	#SH_CMP_TOP+2, d0
	bsr.w	SH_RowPtr
	move.w	$36(a1), d0
	move.w	d4, d1
	bsr.s	SH_PutRow
	lea	$100(a0), a0
	move.w	$38(a1), d0
	move.w	d5, d1
	bsr.s	SH_PutRow
	lea	$100(a0), a0
	moveq	#0, d0
	move.b	$24(a1), d0
	move.w	d6, d1
	bsr.s	SH_PutRow
	bra.w	SH_Flush
SHUC_end:
	rts

; a0 = a row's left border (column 2), d0 = now, d1 = with the item, d7 = 0
; if it cannot be equipped (no arrow, no number).
SH_PutRow:
	movem.l	d0-d7/a0-a1, -(sp)
	movea.l	a0, a1
	move.w	d7, -(sp)
	move.w	d1, -(sp)
	addq.w	#2, a0			; columns 3-5
	move.w	#$8000, d2
	jsr	(loc_FF7E).l		; three cells, right-aligned (it keeps a1)
	move.w	(sp)+, d0
	move.w	(sp)+, d7
	lea	10(a1), a0		; columns 7-9
	tst.w	d7
	beq.s	+
	move.w	#$8000|SH_TILE, 8(a1)	; column 6: the arrow
	move.w	#$8000, d2
	jsr	(loc_FF7E).l
	bra.s	++
+
	move.w	#$801F, 8(a1)
	move.l	#$801F801F, (a0)+
	move.w	#$801F, (a0)
+
	movem.l	(sp)+, d0-d7/a0-a1
	rts

; ---------------------------------------------------------------------------
; d0 = an item (InventoryData offset), d3 = a party slot: a1 = its record;
; d2 = 0 if it cannot equip the item, else 1 and d4, d5, d6 = Attack, Defense
; and Speed with the item on in place of what the Equip screen would take off.
; ---------------------------------------------------------------------------
SH_Simulate:
	movem.l	d0-d1/d3/d7/a0/a2-a4, -(sp)
	lea	(char_stats).w, a1
	move.w	d3, d1
	lsl.w	#7, d1
	adda.w	d1, a1
	lea	(char_inventory).w, a4
	move.w	d3, d1
	lsl.w	#5, d1
	adda.w	d1, a4			; the count (bytes), then the items
	moveq	#0, d2
	lea	(InventoryData).l, a2
	adda.w	d0, a2
	moveq	#0, d1
	move.b	$E(a2), d1		; where: 4 head, 8 one hand, $C both, $10 body, $14 feet, $18 buckle
	beq.s	SHS_end			; not equipment
	move.b	$D(a2), d0
	and.b	$3E(a1), d0		; the characters who can wear it
	beq.s	SHS_end
	moveq	#1, d2
	move.w	$36(a1), d4
	move.w	$38(a1), d5
	moveq	#0, d6
	move.b	$24(a1), d6
	cmpi.b	#8, d1
	beq.s	SHS_one
	cmpi.b	#$C, d1
	beq.s	SHS_both
	lsr.w	#1, d1
	subq.w	#2, d1			; the slot: head 0, body 6, feet 8, buckle $A
	bsr.w	SH_Off
	bra.s	SHS_on
SHS_both:
	moveq	#2, d1
	bsr.w	SH_Off
	moveq	#4, d1
	bsr.w	SH_Off
	moveq	#$C, d1
	bsr.w	SH_Off
	bra.s	SHS_on
SHS_one:
	bsr.w	SH_Hand			; d1 = 2 right, 4 left
	bsr.w	SH_Off
	moveq	#$C, d1			; a two-handed weapon comes off too
	bsr.w	SH_Off
SHS_on:
	moveq	#0, d1
	move.b	8(a2), d1
	add.w	d1, d4
	move.b	9(a2), d1
	add.w	d1, d5
	add.b	$A(a2), d6		; a byte, as loc_98A8 adds it
SHS_end:
	movem.l	(sp)+, d0-d1/d3/d7/a0/a2-a4
	rts

; d1 = a slot, a4 = the inventory: take the first item equipped there off
; d4-d6 (loc_991E).
SH_Off:
	movem.l	d0/d3/d7/a3, -(sp)
	bsr.w	SH_Find
	beq.s	+
	moveq	#0, d0
	move.b	8(a3), d0
	sub.w	d0, d4
	move.b	9(a3), d0
	sub.w	d0, d5
	sub.b	$A(a3), d6
+
	movem.l	(sp)+, d0/d3/d7/a3
	rts

; d1 = a slot, a4 = the inventory: a3 = the record of the first item equipped
; there, Z clear; Z set if none. d0, d3 and d7 are used.
SH_Find:
	lea	2(a4), a3
	move.w	(a4), d7
	beq.s	SHFi_none
	subq.w	#1, d7
	lsr.w	#1, d7
SHFi_loop:
	move.w	(a3)+, d0
	bpl.s	SHFi_next		; not equipped
	move.w	d0, d3
	andi.w	#$F, d3
	cmp.w	d1, d3
	bne.s	SHFi_next
	andi.w	#$FF0, d0
	lea	(InventoryData).l, a3
	adda.w	d0, a3
	moveq	#1, d0			; Z clear
	rts
SHFi_next:
	dbf	d7, SHFi_loop
SHFi_none:
	moveq	#0, d0			; Z set
	rts

; a2 = a one-handed item, a4 = the inventory: d1 = the hand to compare it in.
SH_Hand:
	movem.l	d0/d2-d7/a3, -(sp)
	moveq	#8, d5			; the stat's byte in an item record: Attack
	moveq	#2, d6			; the hand tried first: right
	cmpi.b	#2, (SH_KIND).w
	bne.s	+
	moveq	#9, d5			; Defense
	moveq	#4, d6			; left
+
	moveq	#1, d7			; first only the hands that qualify, then any
SHH_pass:
	moveq	#-1, d1			; the hand found
	moveq	#-1, d4			; what it holds of the stat ($FFFF: none found)
	move.w	d6, d2
	bsr.s	SHH_try
	eori.w	#6, d2			; the other hand (2 <-> 4)
	bsr.s	SHH_try
	tst.w	d1
	bpl.s	+
	subq.w	#1, d7
	bpl.s	SHH_pass
	moveq	#2, d1			; (not reached: the second pass takes any hand)
+
	movem.l	(sp)+, d0/d2-d7/a3
	rts


; d2 = a hand: found (d1) if it qualifies (d7 = 0: any does) and holds less of
; the stat (d5) than the one found so far (d4). A hand under a two-handed
; weapon holds that weapon.
SHH_try:
	movem.l	d1/d7, -(sp)
	move.w	d2, d1
	bsr.w	SH_Find
	bne.s	+
	moveq	#$C, d1
	bsr.w	SH_Find
+
	sne	d0			; d0.b: something held (a3)
	movem.l	(sp)+, d1/d7
	moveq	#0, d3			; nothing held: none of the stat
	tst.b	d0
	beq.s	SHT_compare
	tst.w	d7
	beq.s	SHT_stat		; the second pass: any hand
	tst.b	8(a3)			; an Attack value: a weapon
	bne.s	SHT_weapon
	cmpi.w	#8, d5
	beq.s	SHT_skip		; something else, in the weapon shop
	bra.s	SHT_stat
SHT_weapon:
	cmpi.w	#8, d5
	bne.s	SHT_skip		; a weapon, in the armor shop
SHT_stat:
	move.b	(a3,d5.w), d3
SHT_compare:
	cmp.w	d4, d3
	bcc.s	SHT_skip		; not less (the first tried wins a tie)
	move.w	d3, d4
	move.w	d2, d1
SHT_skip:
	rts

; ---------------------------------------------------------------------------
; Drawing.
; ---------------------------------------------------------------------------
; d7 = party members - 1 (at most five members).
SH_Members:
	move.w	(party_members_num).w, d7
	cmpi.w	#4, d7
	bls.s	+
	moveq	#4, d7
+
	rts

; d0 = a row: a0 = the window's left border cell on it in the plane A buffer.
SH_RowPtr:
	move.w	d0, -(sp)
	lsl.w	#7, d0
	lea	(SH_PLANE+SH_COL*2).l, a0
	adda.w	d0, a0
	move.w	(sp)+, d0
	rts

; d0 = the top row: the window's frame and blank interior down to row 19, in
; the stock windows' tiles (loc_FCE2).
SH_DrawFrame:
	movem.l	d0-d3/a0, -(sp)
	move.w	d0, d3
	move.w	#$9099, d1		; top: corner, edge
	move.w	#$909A, d2
SHD_next:
	move.w	d3, d0
	bsr.w	SH_RowPtr
	bsr.w	SHD_row
	addq.w	#1, d3
	move.w	#$8098, d1		; sides, paper
	move.w	#$801F, d2
	cmpi.w	#SH_BOTTOM, d3
	bcs.s	SHD_next
	move.w	d3, d0
	bsr.w	SH_RowPtr
	move.w	#$8099, d1		; bottom
	move.w	#$809A, d2
	bsr.w	SHD_row
	movem.l	(sp)+, d0-d3/a0
	rts
SHD_row:
	move.w	d1, (a0)+
	moveq	#SH_W-3, d0
-
	move.w	d2, (a0)+
	dbf	d0, -
	ori.w	#$800, d1		; the right end: the left one flipped
	move.w	d1, (a0)
	rts

; d1 words from a1 to a0 (all kept).
SH_Copy:
	movem.l	d1/a0-a1, -(sp)
	subq.w	#1, d1
-
	move.w	(a1)+, (a0)+
	dbf	d1, -
	movem.l	(sp)+, d1/a0-a1
	rts

; The window off: its rows back to the empty plane.
SH_Clear:
	move.w	(SH_Top).w, d0
SHC_row:
	bsr.w	SH_RowPtr
	moveq	#SH_W-1, d1
-
	clr.w	(a0)+
	dbf	d1, -
	addq.w	#1, d0
	cmpi.w	#SH_BOTTOM, d0
	bls.s	SHC_row
	; fall through

; The window's rows, from the buffer to plane A.
SH_Flush:
	movem.l	d0-d3/a0-a1, -(sp)
	move.w	(SH_Top).w, d3
SHFl_row:
	move.w	d3, d0
	bsr.w	SH_RowPtr
	move.w	d3, d0
	lsl.w	#7, d0
	addi.w	#SH_VRAM+SH_COL*2, d0
	moveq	#SH_W*2, d1
	jsr	(LoadDataInVRAMWithOffset).l
	addq.w	#1, d3
	cmpi.w	#SH_BOTTOM, d3
	bls.s	SHFl_row
	movem.l	(sp)+, d0-d3/a0-a1
	rts

; a0 = a string, a1 = a line's mark row in SH_TEXT, d1 = its cells: the line
; through the proportional renderer (a pooled line, VWFShop_Table), with the
; store's window context put back afterwards. The glyph row is a1+$10.
SH_Render:
	movem.l	d0-d7/a0-a5, -(sp)
	lea	(a6), a2
	lea	(SH_Ctx).w, a3
	moveq	#SH_CTX_LEN/4-1, d2
-
	move.l	(a2)+, (a3)+
	dbf	d2, -
	move.w	#$10, $42(a6)		; the scratch rows: 8 cells
	move.w	d1, $44(a6)
	move.w	#$8000, d0
	jsr	(loc_10038).l
	lea	(SH_Ctx).w, a2
	lea	(a6), a3
	moveq	#SH_CTX_LEN/4-1, d2
-
	move.l	(a2)+, (a3)+
	dbf	d2, -
	movem.l	(sp)+, d0-d7/a0-a5
	rts

; The three mark tiles at SH_TILE (right, up, down): ink 1 on the windows'
; paper 2, as the font's.
SH_LoadMarks:
	movem.l	d0-d4/a0-a1, -(sp)
	lea	(SH_Glyphs).l, a0
	lea	(VWFDia_Scratch).w, a1
	moveq	#3*8-1, d4
SHLM_row:
	move.b	(a0)+, d0
	moveq	#0, d1
	moveq	#8-1, d2
SHLM_pixel:
	lsl.l	#4, d1
	add.b	d0, d0
	bcc.s	+
	addq.b	#1, d1			; ink
	bra.s	++
+
	addq.b	#2, d1			; paper
+
	dbf	d2, SHLM_pixel
	move.l	d1, (a1)+
	dbf	d4, SHLM_row
	lea	(VWFDia_Scratch).w, a0
	move.w	#SH_TILE_VDP, d0
	moveq	#3*32, d1
	jsr	(LoadDataInVRAMWithOffset).l
	movem.l	(sp)+, d0-d4/a0-a1
	rts

SH_Glyphs:
	dc.b	$00, $20, $30, $38, $30, $20, $00, $00	; right (the comparison's arrow)
	dc.b	$00, $00, $10, $38, $7C, $00, $00, $00	; up
	dc.b	$00, $00, $7C, $38, $10, $00, $00, $00	; down

SH_Title:
	dc.b	"Can equip", $FC
	even

	endif
