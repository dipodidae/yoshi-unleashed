; =============================================================================
; HOOK: a ground pound's drop crushes without a bounce
; Address:  $01A928-$01A92B (SNES, SA-1 sa1rom), PC offset 0x0A928
; Replaces: `LDA.B #$F8 : STA.B PlayerYSpeed+1` = A9 F8 85 7D in CODE_01A924, vanilla's spin-jump and Yoshi stomp
;           kill (vendor/smw/SMWDisX/bank_01.asm:5548-5551); the same bytes in vanilla and the SA-1 base (only
;           $01A92C's operand is remapped there); no tool writes here (base and built ROM checked 2026-12-17)
; Does:     JML PoundStomp (src/pound/pound.asm): in the drop, back at $01A935 without the bounce (no $7D = $F8, no
;           BoostMarioSpeed); otherwise it redoes both instructions and returns to $01A92C.
; Space:    FREESPACE.md row $01A928-$01A92B (hook)
; =============================================================================
org $01A928
    JML PoundStomp
    assert pc() == $01A92C
