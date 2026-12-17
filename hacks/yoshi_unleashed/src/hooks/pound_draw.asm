; =============================================================================
; HOOK: the ground pound's flip places Mario's and Yoshi's blocks
; Address:  $00E458-$00E45B (SNES, SA-1 sa1rom), PC offset 0x06458
; Replaces: `JSR CODE_00F636 : PLB` = 20 36 F6 AB, CODE_00E458 at the end of DrawMarioAndYoshi
;           (vendor/smw/SMWDisX/bank_00.asm:11477-11479); the same bytes in vanilla, the SA-1 base and the built ROM
;           (checked 2026-12-17; SA-1 Pack runs DrawMarioAndYoshi on the SA-1 from $00E2C2: boost/level_mode.asm:99-122)
; Does:     JML PoundDraw (src/pound/pound.asm): calls CODE_00F636 through the RTL at $0084CF, moves the 4 blocks for
;           the flip's turned steps, then does the replaced `PLB` and DrawMarioAndYoshi's `RTL`.
; Space:    FREESPACE.md row $00E458-$00E45B (hook)
; =============================================================================
org $00E458
    JML PoundDraw
    assert pc() == $00E45C
