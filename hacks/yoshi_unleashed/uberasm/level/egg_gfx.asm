; =============================================================================
; Yoshi Unleashed: the egg art in every room (UberASM level init, every level "*", S-CPU)   uberasm/list.txt "level: *"
; Where: design/eggs.md "Egg art", spikes/egg-vram.md. init: runs once per (sub)level after GM12PrepLevel uploaded the
; sprite GFX (UploadSpriteGFX, SMWDisX bank_00.asm:5325-5360) and before the fade-in, in forced blank (UberASMTool21
; readme.html "Labels"; screwloose uberasm/level/screw_gfx.asm uploads its sheet the same way), so VRAM is free to read
; and write. The eggs are vanilla's Yoshi egg and shell piece (human at the gate, 2026-12-16: never painted over).
; SP3 is $0102 (SpriteGFXFile $0101-$0104 holds SP4..SP1, bank_00.asm:5354-5358). By the room's SP3 file:
; - GFX13 (every level set but castles, ghost houses, switch palaces and koopa kids, SPRITEGFXLIST bank_00.asm:5232-
;   5247): vanilla's egg is at OBJ $100/$101/$110/$111 and its shell piece at $16F already; nothing is written. The
;   first such room since power-on copies both from VRAM into WRAM (!eg_cache) for the switch rooms.
; - GFX0D (the switch palace set B: the switch rooms 0C9 0CA 1D7 1D8, which Yoshi enters): the flat switch (sprite
;   $60, spawned by FlatPalaceSwitch bank_00.asm:14088) draws $100/$101/$110/$111 (bank_02.asm:10212-10215:
;   DATA_02CD45 tiles, DATA_02CD4D page 1) and nothing else there draws page 1 (the rooms' one sprite is $6D, an
;   invisible block), so the copy goes one block right ($102/$103/$112/$113) and its shell piece over $16F. No copy
;   yet (no GFX13 room since power-on, so no egg can exist): no egg tiles.
; - anything else: no egg tiles, and !eg_gfx_tile = !eg_no_tile, so the eggs are not drawn rather than drawn with that
;   set's tiles. Yoshi should never be there (design/eggs.md "Egg art": every level header in sets 1, 7, C and D has a
;   no-Yoshi-intro tileset or is never reached), but the intro only runs on a level's first room.
; The copy is the player's ROM's own picture, taken at run time only: the BPS holds none of it. The egg sprite reads its
; tile from !eg_gfx_tile. The cursor's 8x8 quarter goes into OBJ $069, blank in GFX00 (SP1 in every level set), in
; every room. Nothing to restore: the base re-uploads all four sprite files on every room load (SMW-106). VRAM word =
; $6000 + 16 * OBJ tile (bank_00.asm:5320-5321); the cursor's runs come from ./rf art exgfx.
; =============================================================================
incsrc "../shared/eggs.asm"
incsrc "../gfx/egg_cursor.asm"
if !eg_pitcher
incsrc "../gfx/yoshi_pitch.asm"
endif

!GFX13 = $13
!GFX0D = $0D

init:
    PHB
    PHK
    PLB
    LDA #$80                        ; VRAM address increments after $2119 / $213A
    STA $2115
    LDA $0102|!addr
    CMP #!GFX13
    BEQ .gfx13
    CMP #!GFX0D
    BEQ .palace
    LDA #!eg_no_tile                ; neither: no egg tiles here, and the eggs are not drawn
    STA !eg_gfx_tile
    BRA .cursor
.gfx13
    LDA #!eg_tile
    STA !eg_gfx_tile
    LDA !eg_cache_ok
    BNE .cursor
    JSR CacheEgg
    LDA #$01
    STA !eg_cache_ok
    BRA .cursor
.palace
    LDY.b #!eg_no_tile
    LDA !eg_cache_ok
    BEQ +
    JSR PutEgg
    LDY.b #!eg_tile_palace
+   STY !eg_gfx_tile
.cursor
    REP #$30
    STZ $02
    LDX.w #CursorRuns
    LDY.w #!gfx_eggcursor_runs
    LDA.w #CursorTiles
    JSR Upload
    SEP #$30
if !eg_pitcher
    JSR PitchFrames
endif
    PLB
    RTL

if !eg_pitcher
; Yoshi's pitcher frames into WRAM (design/eggs.md "Hold and throw"): the whole sheet through WMDATA ($2180) with DMA
; channel 2 (A->B, one register), as uberasm/gamemode/eggs.asm end: shows them from there
PitchFrames:
    REP #$20
    LDA.w #!eg_pitch_buf&$FFFF
    STA $2181
    LDA.w #$8000                    ; $4320 = mode 0, $4321 = $80 (WMDATA)
    STA $4320
    LDA.w #PitchTiles
    STA $4322
    LDA.w #!gfx_yoshipitch_bytes
    STA $4325
    SEP #$20
    LDA.b #(!eg_pitch_buf>>16)&$01
    STA $2183
    PHK
    PLA
    STA $4324
    LDA #$04
    STA $420B
    RTS

PitchTiles:
    incbin "../gfx/yoshi_pitch.bin"
endif

; vanilla's egg and shell piece from VRAM into !eg_cache, run by run (VRAM word, words). The PPU's read latch lags one
; word: a $213A read (with $2115 = $80) returns the latch, reloads it from the address and only then steps it, so after
; setting VMADD one dummy $213A read lines the reads up with the words (measured: without it the first word came twice).
CacheEgg:
    REP #$10
    LDX.w #$0000
    LDY.w #$0000
.run
    REP #$20
    LDA.w CacheRuns,y
    STA $2116
    SEP #$20
    LDA $213A
    LDA.w CacheRuns+2,y
    STA $00
.word
    LDA $2139
    STA.l !eg_cache,x
    INX
    LDA $213A
    STA.l !eg_cache,x
    INX
    DEC $00
    BNE .word
    INY #4
    CPY.w #CacheRunsEnd-CacheRuns
    BCC .run
    SEP #$10
    RTS

CacheRuns:                          ; the egg's top row ($100/$101), its bottom row ($110/$111), the shell piece ($16F)
    dw $7000, 32
    dw $7100, 32
    dw $76F0, 16
CacheRunsEnd:

; the copy into a switch room: the egg one block right ($102/$103, $112/$113), the shell piece over $16F
PutEgg:
    REP #$30
    LDY.w #$0000
.run
    LDA.w PutRuns,y
    STA $2116
    LDA.w #$1801
    STA $4320
    LDA.w PutRuns+2,y
    STA $4322
    LDA.w PutRuns+4,y
    STA $4325
    SEP #$20
    LDA.b #!eg_cache>>16
    STA $4324
    LDA #$04
    STA $420B
    REP #$20
    TYA
    CLC
    ADC.w #6
    TAY
    CPY.w #PutRunsEnd-PutRuns
    BCC .run
    SEP #$30
    RTS

PutRuns:                            ; VRAM word, source (bank !eg_cache), bytes
    dw $7020, !eg_cache&$FFFF, 64
    dw $7120, (!eg_cache+64)&$FFFF, 64
    dw $76F0, (!eg_cache+128)&$FFFF, 32
PutRunsEnd:

; one DMA per run (VRAM word, byte offset, bytes) of a sheet stored in this bank. In: AXY 16-bit, X = the runs,
; Y = how many, A = the sheet's tiles, $02 = VRAM words to add to each run. DMA channel 2, A->B into $2118/$2119 (as
; MarioGFXDMA, bank_00.asm:4551-4575).
Upload:
    STA $00
.run
    LDA.w #$1801
    STA $4320
    LDA $0000,x
    CLC
    ADC $02
    STA $2116
    LDA $0002,x
    CLC
    ADC $00
    STA $4322
    LDA $0004,x
    STA $4325
    SEP #$20
    PHK
    PLA
    STA $4324
    LDA #$04
    STA $420B
    REP #$20
    TXA
    CLC
    ADC.w #6
    TAX
    DEY
    BNE .run
    RTS

CursorRuns:
    incsrc "../gfx/egg_cursor.runs.asm"
CursorTiles:
    incbin "../gfx/egg_cursor.bin"
