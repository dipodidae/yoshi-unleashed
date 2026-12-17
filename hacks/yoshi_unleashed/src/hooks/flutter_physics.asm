; =============================================================================
; HOOK: the flutter physics take over the start of the player's vertical physics
; Address:  $00D7E4-$00D7E8 (SNES, SA-1 sa1rom), PC offset 0x057E4
; Replaces: `LDY.W FlightPhase : BNE CODE_00D824` = AC 07 74 D0 3B in the SA-1 base (vanilla AC 07 14 D0 3B: SA-1
;           Pack remaps the operand to $7407), the start of CODE_00D7E4 (vendor/smw/SMWDisX/bank_00.asm:10212-10214);
;           no tool writes here (base and built ROM checked 2026-12-16)
; Does:     JML FlutterPhysics (src/flutter/physics.asm), which redoes both instructions on its vanilla path.
; Space:    FREESPACE.md row $00D7E4-$00D7E8 (hook)
; =============================================================================
org $00D7E4
    JML FlutterPhysics
    NOP
    assert pc() == $00D7E9
