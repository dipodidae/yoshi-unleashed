; =============================================================================
; Yoshi Unleashed: the ground pound's manager (UberASM gamemode $14, S-CPU)   uberasm/list.txt "gamemode: 14", first
; Spec: design/pound.md. The physics are src/pound/pound.asm (the CODE_00D7E4 hook, SA-1); this file holds the pad and
; ends a pound where the physics do not run.
;   init: first GM14 frame of every level and room: no pound.
;   main: before the frame (UberASMTool21 asm/base/gamemode.asm:23-54), before flutter.asm and eggs.asm (the list):
;         the ways out the physics never see (water, an animation, the goal, wings: CODE_00D7E4 does not run in them,
;         bank_00.asm:8940-8944, :7981-7998), then the pad: in states 1-11 Left/Right, A, B, Y and X are taken out of
;         $15-$18 (byetUDLR / axlr: bank_00.asm:819-832, SMW-058), so nothing steers, jumps, turns, aims or tongues; a B
;         press in the landing (8-11), or in the drop up to 6 frames before the impact, is kept and pressed on the
;         first free frame (state 12). In the flip (states 1-5)
;         Mario's extra tiles (a cape, 8x8 hands) are not drawn: $78 bits 2-6 (CODE_00E45D skips a tile per set bit,
;         bank_00.asm:11482-11484; bit 7 must stay clear or Yoshi is not drawn: :11280-11283), so only the 4 blocks
;         PoundDraw turns are seen.
;   end:  after the frame (S-CPU): the flip's step or drawn frame that PoundDraw placed this frame (!pd_step) gets
;         its pixels: Yoshi's body is his duck body (the tuck) on the upright and half steps, and on the quarter and
;         three-quarter steps all 4 blocks point at the quarter-turned copies (uberasm/level/pound_gfx.asm) through
;         DynGfxTilePtr, which the NMI uploads (MarioGFXDMA, bank_00.asm:4551-4608); the drop and the squash point his
;         head and body at the drawn frames (Pose). Paused or in a message box: nothing (no draw ran).
; =============================================================================
incsrc "../shared/pound.asm"
incsrc "../gfx/yoshi_pound.asm"     ; the drawn frames' sheet tiles (./rf art exgfx, gfx/exgfx.toml `yoshipound`)

!mario_top_top  = $0D85|!addr       ; DynGfxTilePtr: Mario's top block (top row; its bottom row at +$0A)
!mario_bot_top  = $0D87|!addr       ; Mario's bottom block
!yoshi_head_top = $0D8B|!addr       ; Yoshi's head (packs/smw/RAM.md player_gfx_ptrs)
!yoshi_body_top = $0D8D|!addr       ; Yoshi's body

init:
    LDA !pd_state
    BEQ +
    LDA.b #!pde_room
    STA !pd_ends
+   STZ !pd_state
    STZ !pd_timer
    STZ !pd_count
    STZ !pd_buffer
    STZ !pd_step
    RTL

main:
    LDA !pd_state
    BEQ .done
    CMP #$06                        ; the flip: Mario's extra tiles stay out of the picture
    BCS +
    LDA $78
    ORA #$7C
    STA $78
+
    LDA $187A|!addr                 ; the ride is over (a hit, a dismount in state 12)
    BEQ .ride
    LDA $71                         ; an animation (pipes, a death), water, the goal walk, Yoshi's wings
    ORA $75
    ORA $1493|!addr
    BNE .halt
    LDA $141E|!addr
    CMP #$02
    BCS .halt
    LDA !pd_state
    CMP.b #!pds_free
    BCS .free
    CMP.b #!pds_impact              ; a jump pressed in the landing is kept
    BCS .keep
    CMP.b #!pds_hang                ; ... and one pressed in the drop's last frames: a press opens a window of
    BNE .lock                       ; !pd_late_jump drop frames, each drop frame closes it by one, the impact keeps it
    LDA !pd_timer
    BNE .lock
    LDA !pd_buffer
    BEQ +
    DEC A
    STA !pd_buffer
+   BIT $16
    BPL .lock
    LDA.b #!pd_late_jump
    STA !pd_buffer
    BRA .lock
.keep
    BIT $16
    BPL .lock
    LDA #$01
    STA !pd_buffer
.lock
    LDA $15                         ; keep Start, Select, Up and Down; L and R (the camera) stay too
    AND #$3C
    STA $15
    LDA $16
    AND #$3C
    STA $16
    LDA $17
    AND #$30
    STA $17
    LDA $18
    AND #$30
    STA $18
.done
    RTL
.free
    LDA !pd_buffer                  ; state 12: the kept jump
    BEQ .done
    STZ !pd_buffer
    LDA $16
    ORA #$80
    STA $16
    RTL
.ride
    LDA.b #!pde_ride
    BRA .end
.halt
    LDA.b #!pde_halt
.end
    STA !pd_ends
    STZ !pd_state
    STZ !pd_timer
    STZ !pd_buffer
    STZ !pd_step
    LDA $15                         ; Down still held never starts another at once
    AND #$04
    BEQ +
    LDA.b #!pd_latched
+   STA !pd_count
    RTL

end:
    LDA $13D4|!addr                 ; paused or in a message box: no draw ran, the last pointers stand
    ORA $1426|!addr
    BNE .done
    LDA !pd_step
    BEQ .done
    STA !pd_shown
    STZ !pd_step
    CMP.b #!pdf_drop
    BCC +
    JMP Pose
+   CMP.b #!pdf_quarter
    BEQ .turned
    CMP.b #!pdf_three
    BEQ .turned
.duck                               ; upright or upside down: his duck body (legs pulled up), over his air body only
    REP #$20
    LDA !yoshi_body_top
    CMP.w #!pd_src_air
    BEQ +
    CMP.w #!pd_src_rise
    BNE .done16
+   LDA.w #!pd_src_duck
    STA !yoshi_body_top
    CLC
    ADC.w #$0200
    STA !yoshi_body_top+$0A
.done16
    SEP #$20
.done
    RTL
.turned
    LDA !pd_rot_ok                  ; no turned copy yet (cannot happen after a level load): the duck body upright
    BEQ .duck
    REP #$20
    LDA.w #!pd_rot_head
    STA !yoshi_head_top
    CLC
    ADC.w #$0040
    STA !yoshi_head_top+$0A
    LDA.w #!pd_rot_body
    STA !yoshi_body_top
    CLC
    ADC.w #$0040
    STA !yoshi_body_top+$0A
    LDA.w #!pd_rot_small
    LDX $19                         ; small: its own riding blocks; big, cape and fire share big's
    BEQ +
    LDA.w #!pd_rot_big
+   STA !mario_top_top
    CLC
    ADC.w #$0040
    STA !mario_top_top+$0A
    CLC
    ADC.w #$0040
    STA !mario_bot_top
    CLC
    ADC.w #$0040
    STA !mario_bot_top+$0A
    SEP #$20
    RTL

; the drawn frames (gfx/src/yoshi_pound.md), over the vanilla frame they are drawn for, as the pitcher frames are
; (uberasm/gamemode/eggs.asm PitchPose); A = the step. The drop (the draw showed state 6 or 7: the hang and the drop),
; over his air frame (head $8500, body $8640 or his rising $8A00): his head looking down, his rising body (the leg
; straight down). The squash (states 8-11: the frame after the impact on, when his squat shows), over his duck frame
; (frame 4: head $8500, body $8940): the eye shut and the shoe pressed flat. Frozen frames too (the draw ran). A turn
; or a tongue frame stays vanilla's.
Pose:
    LDX #$00                        ; the drop's pair
    CMP.b #!pdf_drop
    BEQ +
    LDX #$04                        ; the squash's pair
+   REP #$20
    LDA !yoshi_head_top
    CMP.w #!pd_src_head
    BNE .done16
    LDA !yoshi_body_top
    CMP.l PoseOver,x                ; the body the pair is drawn over (or the drop's other one)
    BEQ +
    CMP.l PoseOver+2,x
    BNE .done16
+   LDA.l PoseHead,x
    STA !yoshi_head_top
    CLC
    ADC.w #!pd_art_bot-!pd_art_top
    STA !yoshi_head_top+$0A
    LDA.l PoseBody,x
    STA !yoshi_body_top
    CLC
    ADC.l PoseBodyRow,x
    STA !yoshi_body_top+$0A
.done16
    SEP #$20
.done
    RTL

macro pd_art(t)
    dw (!pd_art_top&$FFFF)+(<t>*32)
endmacro

PoseOver:                           ; the drop: his air body or his rising body; the squash: his duck body (twice)
    dw !pd_src_air, !pd_src_rise
    dw !pd_src_duck, !pd_src_duck
PoseHead:
    %pd_art(!gfx_yoshi_pound_look_head)
    dw 0
    %pd_art(!gfx_yoshi_pound_shut_head)
    dw 0
PoseBody:
    dw !pd_src_rise                 ; vanilla's rising body: the leg straight down
    dw 0
    %pd_art(!gfx_yoshi_pound_flat_body)
    dw 0
PoseBodyRow:                        ; its bottom row: vanilla's sheet +$200, ours +$100
    dw $0200
    dw 0
    dw !pd_art_bot-!pd_art_top
    dw 0
