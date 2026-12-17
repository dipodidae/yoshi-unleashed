; =============================================================================
; DATA: reserved-bank RATS tags
; Address:  $B08000-$B7FFFF (SNES, SA-1 sa1rom), PC 0x380000-0x3BFFFF (not the last banks: SMW-047 says why)
; Replaces: nothing; the SA-1 base leaves these banks empty (./rf build checks it). SMW-045
; Does:     one RATS tag per bank covering $xx8008-$xxFFFF, so the tools' free-space finders skip our banks
;           (asar libsmw.cpp trypcfreespace skips a valid tag: "STAR", size-1, complement of size-1).
;           `db "STAR"` would raise asar's xkas warning (assembleblock.cpp:1559), so the bytes are spelled out.
; Space:    FREESPACE.md row $B08000-$B7FFFF
; =============================================================================

org $B08000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B18000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B28000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B38000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B48000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B58000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B68000
    db $53,$54,$41,$52 : dw $7FF7,$8008
org $B78000
    db $53,$54,$41,$52 : dw $7FF7,$8008
