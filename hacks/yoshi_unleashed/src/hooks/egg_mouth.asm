; =============================================================================
; HOOK: a Koopa or a shell the tongue brings back is swallowed at once
; Address:  $01F34F-$01F355 (SNES, SA-1 sa1rom), PC offset 0x0F34F
; Replaces: `LDA.W SpriteTweakerE,Y : AND.B #$02 : BEQ CODE_01F373` = B9 2C 76 29 02 F0 1D in the SA-1 base (vanilla
;           B9 86 16 29 02 F0 1D: SA-1 Pack remaps $1686 to $762C), the "stays in Yoshi's mouth" test in CODE_01F344
;           (vendor/smw/SMWDisX/bank_01.asm:15482-15484); no tool writes here (base and built ROM checked 2026-12-17)
; Does:     JML EggMouth (src/eggs/swallow.asm): vanilla Koopas, Parakoopas and shells ($04-$0C) go to the instant eat
;           (CODE_01F373, so the gulp lays an egg at once), everything else takes vanilla's test.
; Space:    FREESPACE.md row $01F34F-$01F355 (hook)
; =============================================================================
org $01F34F
    JML EggMouth
    NOP #3
    assert pc() == $01F356
