; =============================================================================
; Yoshi Unleashed: the flutter's animation and sound (UberASM gamemode $14, S-CPU)   uberasm/list.txt "gamemode: 14"
; The physics are a vanilla hook (src/flutter/physics.asm, design/flutter.md); this file shows them.
;   init: first GM14 frame of every level and sublevel (pipe, door): the flutter state starts armed and still.
;   end:  after the sprites ran, so Yoshi's own body DMA source is already in DynGfxTilePtr+8/+$12 (HandleOffYoshi,
;         SMWDisX bank_01.asm:14838-14897); while Yoshi kicks we point it at a kick pose instead, and the NMI uploads
;         it (MarioGFXDMA, bank_00.asm:4551-4608) with this pass's picture.
; Kick poses (stand-in until the M0-5/M0-6 art): Yoshi's own walk-frame bodies 0, 1, 2 (YoshiBodyTiles $06/$07/$08 ->
; SprTilemap[SprTilemapOffset[$35] = $C4 + n] = tiles $02/$06/$0A -> WRAM $8500 + tile * 32, read from the ROM
; 2026-12-16), 3 frames each (Yoshi's Island). The cape image ($13DF) is never written here: a caped rider's cape is
; vanilla's (no cape flap, M0-4c, design/flutter.md). Sounds: shared/flutter.asm, design/sfx.md.
; =============================================================================
incsrc "../shared/flutter.asm"

!yoshi_body_top = $0D8D|!addr       ; DynGfxTilePtr+8: Yoshi's body, top row source (bank $7E)
!yoshi_body_bot = $0D97|!addr       ; DynGfxTilePtr+$12: bottom row (+$200)

init:
    LDA #$01
    STA !fl_st
    STZ !fl_cd
    STZ !fl_used
    STZ !fl_ext
    STZ !fl_rel
    STZ !fl_bounce
    STZ !fl_perfect
    STZ !fl_anim
    RTL

end:
    LDA $13D4|!addr                 ; paused, or a message box ($1426: GM14 returns before the sprite loop,
    ORA $1426|!addr                 ; bank_00.asm:4405-4409): no sprite loop ran, so the pose we wrote last stands
    BNE .done
    LDA $9D                         ; frozen (an egg's hitstop): the sprite loop still drew Yoshi, and HandleOffYoshi
    BEQ .run                        ; put his own body back (bank_01.asm:14504, :14838-14897), so the current pose is
    LDA !fl_anim                    ; shown again, not stepped; a flutter that ended on that frame shows none
    BEQ .done
    LDA !fl_st
    CMP #$02
    BNE .idle
    LDA $187A|!addr
    BNE .show
    RTL
.run
    LDA !fl_st
    CMP #$02
    BNE .idle
    LDA $187A|!addr
    BEQ .idle
    LDA !fl_anim                    ; the first kick frame: pose 0 and the flutter's own sound
    BNE .step
    INC !fl_anim
    STZ !fl_kick_p
    LDA.b #!fl_kick_frames
    STA !fl_kick_t
    JSR StartSound
    BRA .show
.step
    DEC !fl_kick_t
    BNE .show
    LDA.b #!fl_kick_frames
    STA !fl_kick_t
    LDA !fl_kick_p
    INC A
    CMP #$03
    BCC +
    LDA.b #!fl_sfx_kick               ; a loop: the kick sound again
    STA $1DF9|!addr
    LDA #$00
+   STA !fl_kick_p
.show
    LDA !fl_kick_p
    ASL
    TAX
    REP #$20
    LDA KickBody,x
    STA !yoshi_body_top
    CLC
    ADC.w #$0200
    STA !yoshi_body_bot
    SEP #$20
.done
    RTL
.idle
    STZ !fl_anim
    RTL

StartSound:
    LDA !fl_ext
    BEQ +
    LDA.b #!fl_sfx_extended
    STA $1DF9|!addr
    JMP Puff
+   LDA !fl_perfect
    BEQ +
    LDA.b #!fl_sfx_perfect
    STA $1DFC|!addr
    JSR Puff
+   LDA.b #!fl_sfx_kick
    STA $1DF9|!addr
    RTS

; a puff at Yoshi's feet for a Perfect or an extended flutter (pillar 5): vanilla's smoke puff, smoke sprite 1 for $1B
; frames as CODE_028A44 spawns it (bank_02.asm:1298-1317), in the first free of the 4 smoke slots (SmokeSpriteNumber
; $17C0, Y $17C4, X $17C8, timer $17CC: rammap.asm:1801-1804; low bytes, drawn against the camera); none free: none
Puff:
    LDY $18DF|!addr                 ; CurrentYoshiSlot + 1, this frame's
    BEQ .done
    DEY
    LDX #$03
-   LDA $17C0|!addr,x
    BEQ .found
    DEX
    BPL -
.done
    RTS
.found
    LDA #$01
    STA $17C0|!addr,x
    LDA !E4,y
    STA $17C8|!addr,x
    LDA !D8,y
    CLC
    ADC.b #!fl_puff_dy
    STA $17C4|!addr,x
    LDA #$1B
    STA $17CC|!addr,x
    RTS

KickBody:                           ; Yoshi's walk-frame bodies 0, 1, 2 (header)
    dw $8540, $85C0, $8640
