; =============================================================================
; Yoshi Unleashed: the ground pound's frames in WRAM (UberASM level init, every level "*", S-CPU)   uberasm/list.txt
; Spec: design/pound.md "The flip". init: runs once per (sub)level in forced blank, after GM12PrepLevel (UberASMTool21
; readme.html "Labels"). Once per power-on (!pd_rot_ok, I-RAM, cleared on reset) it turns the 6 blocks the flip shows a
; quarter counter-clockwise from their WRAM sheets into !pd_rot_buf: Yoshi's head and duck body ($7E8500 sheet, GFX33
; unpacked at boot: bank_00.asm:6250-6291), small and big Mario's riding blocks ($7E2000 sheet, GFX32 unpacked at boot:
; :2297-2303). The sheets never change after GM01, so the turned copy holds until a reset. Yoshi's and Mario's dynamic
; tiles are DMA'd from bank $7E (MarioGFXDMA, :4551-4608), so the copy lives in bank $7E. About 100k cycles, once.
; Every room it also copies the drawn frames (the drop's head looking down, the squash's shut eye and flat shoe:
; gfx/exgfx.toml `yoshipound`, gfx/src/yoshi_pound.md) into !pd_art_top / !pd_art_bot, as egg_gfx.asm copies the
; pitcher frames (WMDATA through DMA channel 2).
; =============================================================================
incsrc "../gfx/yoshi_pound.asm"
incsrc "../shared/pound.asm"

init:
    JSR Frames
    LDA !pd_rot_ok
    BNE .done
    PHB
    LDA #$7E
    PHA
    PLB
    REP #$30
    LDX.w #$0000
-   LDA.l TurnList,x
    STA $04
    LDA.l TurnList+2,x
    STA $06
    PHX
    JSR TurnBlock
    PLX
    INX #4
    CPX.w #TurnListEnd-TurnList
    BCC -
    SEP #$30
    PLB
    LDA #$01
    STA !pd_rot_ok
.done
    RTL

; the drawn frames' top rows (sheet bytes 0-191) and bottom rows (bytes 512-703) into WRAM
Frames:
    REP #$20
    LDA.w #!pd_art_top&$FFFF
    LDX.b #FramesTop-FramesTiles
    JSR .run
    LDA.w #!pd_art_bot&$FFFF
    LDX.b #FramesBot-FramesTiles
    JSR .run
    SEP #$20
    RTS
.run                                ; A = the WRAM address, X = the source's offset in FramesTiles; A 16-bit
    STA $2181
    LDA.w #$8000                    ; $4320 = mode 0, $4321 = $80 (WMDATA)
    STA $4320
    TXA
    AND.w #$00FF
    CLC
    ADC.w #FramesTiles
    STA $4322
    LDA.w #!pd_art_bytes
    STA $4325
    SEP #$20
    LDA.b #(!pd_art_top>>16)&$01
    STA $2183
    PHK
    PLA
    STA $4324
    LDA #$04
    STA $420B
    REP #$20
    RTS

FramesTiles:                        ; the sheet's first 192 bytes of each row (gfx/exgfx.toml `yoshipound`)
FramesTop:
    incbin "../gfx/yoshi_pound.bin":0..!pd_art_bytes
FramesBot:
    incbin "../gfx/yoshi_pound.bin":$200..$200+!pd_art_bytes

; source block (top-left tile in a 16-tile-wide sheet, bank $7E), destination (top row, then the bottom row at +$40)
TurnList:
    dw !pd_src_head, !pd_rot_head&$FFFF
    dw !pd_src_duck, !pd_rot_body&$FFFF
    dw $5800, !pd_rot_small&$FFFF           ; small Mario riding: block $E0, then $F0
    dw $5C00, (!pd_rot_small+$80)&$FFFF
    dw $3840, !pd_rot_big&$FFFF             ; big Mario riding: block $61, then $C0
    dw $5000, (!pd_rot_big+$80)&$FFFF
TurnListEnd:

; one 16x16 block a quarter turn counter-clockwise: new(x, y) = old(15 - y, x). In: A, X, Y 16-bit, DB = $7E,
; $04 = source, $06 = destination. Per bitplane (tile bytes 0/1 hold planes 0/1 of row r at 2r, 2r+1; 16/17 planes
; 2/3), each old row (16 pixels, bit 15 = x 0) gives one bit to each new row: shifted out low bit first (new row 0
; first), rolled into the new rows' low bit (so old row 0 ends in bit 15, new x 0).
TurnBlock:
    STZ $08                         ; the plane's byte in a tile row: 0, 1, 16, 17
.plane
    LDX.w #$001E
-   STZ.w !pd_turn_rows,x
    DEX #2
    BPL -
    LDY.w #$0000                    ; old row
.row
    TYA                             ; X = its left tile's byte: source + (row & 8 ? $200) + 2 * (row & 7) + plane
    AND.w #$0007
    ASL
    CLC
    ADC $08
    STA $0A
    TYA
    AND.w #$0008
    BEQ +
    LDA.w #$0200
+   CLC
    ADC $0A
    ADC $04
    TAX
    SEP #$20
    LDA $0000,x                     ; left tile: pixels 0-7, the high byte
    XBA
    LDA $0020,x                     ; right tile: 8-15
    REP #$20
    STA $00
    LSR $00 : ROL.w !pd_turn_rows+$00
    LSR $00 : ROL.w !pd_turn_rows+$02
    LSR $00 : ROL.w !pd_turn_rows+$04
    LSR $00 : ROL.w !pd_turn_rows+$06
    LSR $00 : ROL.w !pd_turn_rows+$08
    LSR $00 : ROL.w !pd_turn_rows+$0A
    LSR $00 : ROL.w !pd_turn_rows+$0C
    LSR $00 : ROL.w !pd_turn_rows+$0E
    LSR $00 : ROL.w !pd_turn_rows+$10
    LSR $00 : ROL.w !pd_turn_rows+$12
    LSR $00 : ROL.w !pd_turn_rows+$14
    LSR $00 : ROL.w !pd_turn_rows+$16
    LSR $00 : ROL.w !pd_turn_rows+$18
    LSR $00 : ROL.w !pd_turn_rows+$1A
    LSR $00 : ROL.w !pd_turn_rows+$1C
    LSR $00 : ROL.w !pd_turn_rows+$1E
    INY
    CPY.w #$0010
    BCC .row
    LDY.w #$0000                    ; the new rows into the destination: rows 8-15 in the bottom row (+$40)
.out
    STY $0C
    TYA
    AND.w #$0007
    ASL
    CLC
    ADC $08
    STA $0A
    TYA
    AND.w #$0008
    BEQ +
    LDA.w #$0040
+   CLC
    ADC $0A
    ADC $06
    TAX
    LDA $0C
    ASL
    TAY
    LDA.w !pd_turn_rows,y
    SEP #$20
    STA $0020,x                     ; low byte: the right tile
    XBA
    STA $0000,x                     ; high byte: the left tile
    REP #$20
    LDY $0C
    INY
    CPY.w #$0010
    BCC .out
    LDA $08                         ; the next plane: 0, 1, 16, 17
    INC A
    CMP.w #$0002
    BNE +
    LDA.w #$0010
+   STA $08
    CMP.w #$0012
    BCS +
    JMP .plane
+   RTS
