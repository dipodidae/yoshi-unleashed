; =============================================================================
; HOOK: the camera keeps up with the ground pound's drop
; Address:  $00F823-$00F827 (SNES, SA-1 sa1rom), PC offset 0x07823
; Replaces: `LDX #$00 : STX ScreenScrollAtWill` = A2 00 8E 04 74 in the SA-1 base and the built ROM (A2 00 8E 04 14 in
;           vanilla: SA-1 Pack moves $1404 to $7404), CODE_00F7F4's scroll-down path just before `BRA CODE_00F883`
;           (vendor/smw/SMWDisX/bank_00.asm:13808-13810; checked 2026-12-17)
; Does:     JSL PoundCam (src/pound/pound.asm): the two instructions, then in a pound (states 7-12) up to 3 px more
;           camera, so it goes down 8 px a frame, not vanilla's 5 (design/pound.md "Camera", spikes/pound-camera.md)
; Space:    FREESPACE.md row $00F823-$00F827 (hook)
; =============================================================================
org $00F823
    JSL PoundCam
    NOP
    assert pc() == $00F828
