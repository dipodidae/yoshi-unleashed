; =============================================================================
; HOOK: a stomp arms the extended flutter
; Address:  $01AA33-$01AA36 (SNES, SA-1 sa1rom), PC offset 0x0AA33
; Replaces: `LDA.B PlayerIsClimbing : BNE Return01AA41` = A5 74 D0 0A, the start of BoostMarioSpeed
;           (vendor/smw/SMWDisX/bank_01.asm:5694-5696); the same bytes in vanilla and the SA-1 base (SA-1 Pack remaps
;           only $01AA30-$01AA31: SA1-Pack-140/remap/addr.asm:14496); no tool writes here (checked 2026-12-16)
; Does:     JML FlutterBounce (src/flutter/physics.asm): sets !fl_bounce unless climbing, then back into vanilla.
; Space:    FREESPACE.md row $01AA33-$01AA36 (hook)
; =============================================================================
org $01AA33
    JML FlutterBounce
    assert pc() == $01AA37
