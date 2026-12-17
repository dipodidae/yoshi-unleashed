; =============================================================================
; HOOK: fruit never shows an egg: vanilla's berry reward comes out of Yoshi directly
; Address:  $01F125-$01F12C (SNES, SA-1 sa1rom), PC offset 0x0F125
; Replaces: `STA.W YoshiEggSpriteHatch : LDY.B #$20 : STY.W EggLaidTimer` = 8D DA 78 A0 20 8C DE 78 in the SA-1 base
;           (vanilla 8D DA 18 A0 20 8C DE 18: SA-1 Pack remaps $18DA/$18DE to $78DA/$78DE), CODE_01F125, which makes
;           Yoshi lay a Yoshi egg holding the reward of the 10th red or the 2nd pink berry (vendor/smw/SMWDisX/
;           bank_01.asm:15198-15201; the lay: CODE_01EC78, :14618-14667); no tool writes here (base and built ROM
;           checked 2026-12-17)
; Does:     JML EggBerry (src/eggs/swallow.asm): the reward sprite pops out of Yoshi's mouth at once, then the RTS at
;           $01F12D (Return01F12D).
; Space:    FREESPACE.md row $01F125-$01F12C (hook)
; =============================================================================
org $01F125
    JML EggBerry
    NOP #4
    assert pc() == $01F12D
