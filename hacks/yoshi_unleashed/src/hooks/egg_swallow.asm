; =============================================================================
; HOOK: every swallow can lay an egg
; Address:  $01F0D3-$01F0D7 (SNES, SA-1 sa1rom), PC offset 0x0F0D3
; Replaces: `LDA.B #!SFX_GULP : STA.W SPCIO0` = A9 06 8D F9 7D in the SA-1 base (vanilla A9 06 8D F9 1D: SA-1 Pack
;           remaps the operand to $7DF9), the start of CODE_01F0D3 (vendor/smw/SMWDisX/bank_01.asm:15159-15161); no
;           tool writes here (base and built ROM checked 2026-12-16)
; Does:     JML EggSwallow (src/eggs/swallow.asm), which redoes both instructions and returns to $01F0D8.
; Space:    FREESPACE.md row $01F0D3-$01F0D7 (hook)
; =============================================================================
org $01F0D3
    JML EggSwallow
    NOP
    assert pc() == $01F0D8
