; =============================================================================
; Yoshi Unleashed: the egg manager (UberASM gamemode $14; init: S-CPU, end: SA-1)   uberasm/list.txt "gamemode: 14"
; Spec: design/eggs.md "The trail", "The line". The eggs are pixi/sprites/egg.asm (SA-1, inside the sprite loop);
; this file only records where Yoshi went and keeps the line count honest.
;   init: first GM14 frame of every level and room: no line, no aim; the trail is refilled on the first end:.
;   end:  after the sprites, on the SA-1 (`;>sa1 end`, UberASMTool21 readme "SA-1"; it touches only I-RAM, BW-RAM
;         and sprite tables): one scan of the slots (line count check, eggs on air samples), then this frame's
;         trail sample (Yoshi's Island CODE_04DE7E, bank04.asm:11856-11961): in the air (or on a sprite platform)
;         every frame, on the ground per 1.375 px of horizontal travel, and every frame while a line egg still
;         stands on an air sample.
; =============================================================================
;>sa1 end
incsrc "../shared/eggs.asm"

!yoshi_head_top = $0D8B|!addr       ; DynGfxTilePtr+6: Yoshi's head, top row source (packs/smw/RAM.md player_gfx_ptrs)
!yoshi_head_bot = $0D95|!addr       ; DynGfxTilePtr+$10: bottom row (+$200)
!yoshi_body_top = $0D8D|!addr       ; DynGfxTilePtr+8: Yoshi's body, top row source
!yoshi_body_bot = $0D97|!addr       ; DynGfxTilePtr+$12: bottom row (+$200)
if !eg_pitcher
incsrc "../gfx/yoshi_pitch.asm"     ; the pitcher frames' sheet tiles (./rf art exgfx, gfx/exgfx.toml `yoshipitch`)
endif

init:
    LDA !eg_hitstop                 ; a freeze cut short by the room change: let go of the player
    BEQ +
    STZ !eg_hitstop
    STZ $13FB|!addr
+   STZ !eg_count
    STZ !eg_aim
    STZ !eg_timer
    STZ !eg_held
    STZ !eg_press
    STZ !eg_cancel
    STZ !eg_trail_ok
    STZ !eg_platform
    STZ !eg_respawn                 ; carried eggs come back with a carried Yoshi (design/eggs.md "Carried eggs");
    LDA $0DC1|!addr                 ; no Yoshi brought into this room (CarryYoshiThruLvls): they are lost
    BNE +
    STZ !eg_save_n
    RTL
+   LDA !eg_save_n
    BEQ +
    LDA #$01
    STA !eg_respawn
+   RTL

; S-CPU, before the frame (UberASMTool21 asm/base/gamemode.asm:23-54): on Yoshi the A button is the egg button
; (design/eggs.md "Aiming and throwing"). An A press sets !eg_press; A comes out of $18, $17 and $15 bit 7 (which
; then holds B alone, from byetudlrP1Hold: the NMI ORs A into it, bank_00.asm:818-824). With Down held the press
; stays for vanilla, which dismounts (bank_01.asm:14749-14770), and cancels an aim. Y (or X) while aiming cancels
; and is taken out of $16 so the tongue stays in (bank_01.asm:15292-15297); during the throw it is only taken out.
main:
    STZ !eg_cancel
    LDA !eg_hitstop                 ; a kill's freeze (pixi/sprites/egg.asm Hitstop): count down, let go; an A press
    BEQ .free                       ; in it stays pending for the first free frame
    DEC !eg_hitstop
    BEQ .let_go
    LDA #$01                        ; still frozen: hold both again before this frame's player routine (Yoshi clears
    STA $9D                         ; $13FB at the top of his code in every sprite loop, bank_01.asm:14524; GM14 runs
    STA $13FB|!addr                 ; the player routine before the sprites, bank_00.asm:4530-4534)
    BRA .held
.let_go
    STZ $13FB|!addr                 ; (a keyhole that started meanwhile sets both again from KeyholeTimer at the top of
                                    ; every player routine, bank_00.asm:7844-7847, before anything reads them)
    LDA $71                         ; (an animation that started meanwhile keeps its own $9D)
    BNE .held
    STZ $9D
    BRA .held
.free
    LDA !eg_aim                     ; RECOVER: a press made in it stays pending, and the next egg comes up at its end
    CMP #!ega_recover
    BEQ .held
    STZ !eg_press
.held
    LDA !eg_aim                     ; the recovery after a throw
    CMP #!ega_recover
    BNE +
    LDA $9D
    BNE +
    DEC !eg_timer
    BNE +
    STZ !eg_aim
+   JSR CheckHeld
    LDA $187A|!addr
    BEQ .done
    LDA $15
    AND #$04
    BEQ .egg_button
    BIT $18                         ; Down+A: vanilla's A
    BPL .done
    JSR Aiming
    BCS .done
    INC !eg_cancel
.done
    RTL
.egg_button
    BIT $18
    BPL +
    INC !eg_press
    JSR Knock
+   LDA $18
    AND #$7F
    STA $18
    LDA $17
    AND #$7F
    STA $17
    LDX $0DA0|!addr                 ; the pad in use (ControllersPresent, bank_00.asm:818-820)
    BPL +
    LDX $0DB3|!addr
+   LDA $15
    AND #$7F
    STA $00
    LDA $0DA2|!addr,x               ; byetudlrP1Hold: B without A
    AND #$80
    ORA $00
    STA $15
    BIT $16                         ; Y or X newly pressed
    BVC .done
    LDA !eg_aim
    CMP #!ega_throw
    BEQ .no_tongue
    JSR Aiming
    BCS .done
    INC !eg_cancel
.no_tongue
    LDA $16
    AND #$BF
    STA $16
    RTL

; an A press that can bring no egg up plays a soft knock (design/eggs.md "Aiming and throwing"): no egg in hand (idle
; or RECOVER) and no egg in the line, something in Yoshi's mouth (YoshiSwallowTimer) or his tongue out or on its way
; (YoshiStartEatTimer, then his !1594: bank_01.asm:15147-15157). A press in RECOVER with an egg in the line waits for
; its end instead (main:).
Knock:
    LDA !eg_aim
    BEQ +
    CMP #!ega_recover
    BNE .no
+   LDA !eg_count
    BEQ .knock
    LDA $18AC|!addr
    ORA $18AE|!addr
    BNE .knock
    LDX $18E2|!addr                 ; YoshiIsLoose: last frame's Yoshi slot + 1
    BEQ .no
    LDA !1594-1,x
    BEQ .no
.knock
    LDA.b #!eg_sfx_empty
    STA $1DFC|!addr
.no
    RTS

; carry clear while the wind-up or the aim runs
Aiming:
    LDA !eg_aim
    CMP #!ega_windup
    BCC .no
    CMP #!ega_throw
    BCS .no
    CLC
    RTS
.no
    SEC
    RTS

; an aim whose held egg is gone (a slot wiped under it) goes back to idle
CheckHeld:
    LDA !eg_aim
    BEQ .ok
    CMP #!ega_recover
    BEQ .ok
    LDX !eg_held
    BEQ .reset
    DEX
    LDA !14C8,x
    CMP #$08
    BNE .reset
    LDA !7FAB9E,x
    CMP.b #!egg_sprite
    BNE .reset
    LDA !C2,x
    CMP.b #!egs_held
    BEQ .ok
.reset
    STZ !eg_aim
    STZ !eg_held
.ok
    RTS

end:
if !eg_pitcher
    JSR PitchPose                   ; also on frozen frames: the sprite loop still drew Yoshi's own head and body
else
    JSR ThrowPose                   ; also on frozen frames: the sprite loop still drew Yoshi's own head
endif
    LDA $71                         ; Mario dies: the eggs are lost (the death runs frozen, so before the check below)
    CMP #$09
    BNE +
    STZ !eg_save_n
    STZ !eg_respawn
    RTL
+   LDA $13D4|!addr                 ; paused: the trail waits
    BNE .wait
    LDA $9D                         ; frozen: the trail waits, but not in a pipe animation (a pipe entry freezes the
    BEQ +                           ; game, bank_00.asm:13237; the line still follows Yoshi in: egg.asm Main)
    JSR PipeBit
    BNE +
.wait
    RTL
+   JSR Scan
    LDX $18DF|!addr                 ; CurrentYoshiSlot, set by Yoshi in this frame's sprite loop (bank_01.asm:14536-14538)
    BNE +
    RTL
+   DEX
    LDA !14E0,x                     ; $00 = Yoshi's X, $02 = his Y + 16 (the body row)
    XBA
    LDA !E4,x
    REP #$20
    STA $00
    SEP #$20
    LDA !14D4,x
    XBA
    LDA !D8,x
    REP #$21
    ADC.w #!eg_body_dy
    STA $02
    SEP #$20
    LDA !eg_trail_ok
    BNE +
    JSR FillTrail
    BRA .done
+   REP #$20                        ; $08 = delta X this frame, $04 = its size, at most 15 px
    LDA $00
    SEC
    SBC !eg_prev_x
    STA $08
    BPL +
    EOR #$FFFF
    INC A
+   CMP.w #$0010
    BCC +
    LDA.w #$000F
+   STA $04
    LDA $00
    STA !eg_prev_x
    SEP #$20
    STZ !eg_platform
    JSR PipeBit                     ; a pipe animation: a sample every frame, as in the air, so the line follows Yoshi
    BNE .air                        ; through the pipe (an exit up or down moves him without any X travel)
    LDA $187A|!addr                 ; ridden: Mario's state; unridden: Yoshi's own floor contact
    BEQ .unridden
    LDA $1471|!addr                 ; StandOnSolidSprite: on a sprite platform the eggs bunch (YI)
    BEQ +
    INC !eg_platform
    BRA .air
+   LDA $72
    BNE .air
    BRA .ground
.unridden
    LDA !1588,x
    AND #$04
    BEQ .air
.ground
    JSR Ground
    BRA .done
.air
    LDA #$01
.write
    JSR Write
.done
    LDA !eg_respawn                 ; Yoshi is here: the carried eggs come back
    BEQ +
    JSR Respawn
+   RTL

; the saved line, front first, as line eggs at Yoshi; each slides back from delay 1
Respawn:
    STZ !eg_respawn
    LDX $18DF|!addr
    BEQ .done
    DEX
    STZ $0E
-   LDA $0E
    CMP !eg_save_n
    BCS .done
    TAY
    LDA !eg_save_c,y
    STA $0F
    INC $0E                         ; line position 1..n
    LDA.b #!egs_line
    STA $0D
    JSL !eg_spawn_long
    BCS .done
    INC !eg_count
    BRA -
.done
    RTS

; on the ground: a sample per 22/16 px of travel, up to 4 a frame, spaced back along this frame's movement (YI writes
; one a frame at most, so a fast Yoshi stretched its line and the leftover travel piled up: design/eggs.md
; "The trail"); none due: one anyway while a line egg stands on an air sample. In: $00/$02 position, $04 |delta X|,
; $08 delta X, $0E Scan's air flag.
Ground:
    REP #$20
    LDA !eg_trail_acc
    AND.w #$00FF
    STA $0A
    LDA $04
    ASL #4
    CLC
    ADC $0A
    LDX #$00
-   CMP.w #!eg_ground_step
    BCC +
    SBC.w #!eg_ground_step
    INX
    CPX #$04
    BCC -
    CMP.w #!eg_ground_step          ; still more (a pipe, a push): the rest is dropped
    BCC +
    LDA.w #!eg_ground_step-1
+   STA $0A                         ; the leftover, < 22
    SEP #$20
    STA !eg_trail_acc
    TXA
    BNE .samples
    LDA $0E                         ; none due: one anyway while a line egg stands on an air sample
    BEQ +
    LDA #$00
    JSR Write
+   RTS
.samples
    STX $0F
    REP #$20
    LDA $00
    STA $0C
    SEP #$20
-   DEC $0F                         ; sample j = n-1 .. 0 stands (leftover + 22 j) / 16 px back along the move
    LDA $0F
    ASL
    TAX
    REP #$20
    LDA.l Step22,x
    CLC
    ADC $0A
    LSR #4
    STA $06
    LDA $08
    BMI +
    LDA $0C
    SEC
    SBC $06
    BRA ++
+   LDA $0C
    CLC
    ADC $06
++  STA $00
    SEP #$20
    LDA #$00
    JSR Write
    LDA $0F
    BNE -
    REP #$20
    LDA $0C
    STA $00
    SEP #$20
    RTS

Step22:                             ; 22 j, j = 0-3
    dw 0, 22, 44, 66

; the next sample, flag in A (1 = in the air); position $00 (X) / $02 (Y). A sample written in a pipe animation also
; carries bit 1 (PipeBit). Keeps $0F (Ground's loop counter).
Write:
    PHA
    JSR PipeBit
    ORA $01,s
    STA $01,s
    LDA !eg_trail_i
    INC A
    AND.b #!eg_trail_n-1
    STA !eg_trail_i
    TAX
    PLA
    STA.l !eg_trail_f,x
    TXA
    ASL
    TAX
    REP #$20
    LDA $00
    STA.l !eg_trail_x,x
    LDA $02
    STA.l !eg_trail_y,x
    SEP #$20
    RTS

; a new room: every sample is Yoshi's position, on the ground
FillTrail:
    LDX #$00
-   REP #$20
    LDA $00
    STA.l !eg_trail_x,x
    LDA $02
    STA.l !eg_trail_y,x
    SEP #$20
    INX #2
    BNE -
    LDX.b #!eg_trail_n-1
    JSR PipeBit                     ; a room entered by pipe: its first samples are in the pipe, and air samples (3), so
    BEQ +                           ; the trail samples every frame until the line has come out after Yoshi
    ORA #$01
+
-   STA.l !eg_trail_f,x
    DEX
    BPL -
    STZ !eg_trail_i
    STZ !eg_trail_acc
    REP #$20
    LDA $00
    STA !eg_prev_x
    SEP #$20
    LDA #$01
    STA !eg_trail_ok
    RTS

; A = 2 while Mario is in a pipe animation ($71 = 5 or 6: horizontal or vertical pipe; rammap.asm:571-572), else 0:
; the eggs on such a sample are drawn behind the foreground, as Yoshi is in a pipe (pixi/sprites/egg.asm Prio). The
; cannon pipe's shot (7) is a flight through the open air, so its samples are plain air samples.
PipeBit:
    LDA $71
    SEC
    SBC #$05
    CMP #$02
    LDA #$00
    BCS +
    LDA #$02
+   RTS

; one pass over the slots: $05 = line eggs, $0E = non-zero when one stands on an air sample; each line egg's colour
; goes to the carried-eggs list by its position (not while a respawn is pending: the room's line is still empty).
; The count must match !eg_count; if a slot vanished under the line, renumber it 1..n in slot order.
; a pitcher sheet tile's WRAM address: the buffer + (t & 15) * 32 + (t >> 4) * 512
macro pitch_src(t)
    dw (!eg_pitch_buf&$FFFF)+((<t>&$0F)*32)+((<t>&$F0)*32)
endmacro

; Yoshi's pitcher frames (design/eggs.md "Hold and throw", the frame list): reach for WINDUP's last 3 frames, set while
; aiming and on the throwing press, swing for the 2 frames after it, release for the 3rd, follow from the launch for 6.
; The head over his plain or rising head only (as ThrowPose: a turn or a tongue frame stays), the body only while he
; stands on the ground (walking or in the air his legs stay vanilla's). The sheet is in WRAM (uberasm/level/
; egg_gfx.asm), 16 tiles wide, so a block's bottom row is +$200 from its top, as in vanilla's.
if !eg_pitcher
PitchPose:
    LDA $187A|!addr
    BEQ .done
    LDA !eg_aim
    CMP #!ega_windup
    BNE +
    LDA !eg_timer
    CMP #$04
    BCS .done
    LDX #$00                        ; reach
    BRA .show
+   CMP #!ega_aim
    BEQ .set
    CMP #!ega_throw
    BNE .recover
    LDA !eg_timer                   ; Held counted the frame down: 4 on the press frame, then 3, 2, 1
    CMP #$04
    BCS .set
    LDX #$04                        ; swing
    CMP #$02
    BCS .show
    LDX #$06                        ; release
    BRA .show
.recover
    CMP #!ega_recover
    BNE .done
    LDA !eg_timer
    CMP.b #!eg_recover_frames-!eg_pose_tail+1
    BCC .done
    LDX #$08                        ; follow
    BRA .show
.set
    LDX #$02
.show
    REP #$20
    LDA !yoshi_head_top
    CMP.w #$8500
    BEQ +
    CMP.w #$8680
    BNE .done16
+   LDA.l PitchHead,x
    STA !yoshi_head_top
    CLC
    ADC.w #$0200
    STA !yoshi_head_bot
    SEP #$20
    LDA $72                         ; standing on the ground: the body too
    ORA $7B
    BNE .done
    REP #$20
    LDA.l PitchBody,x
    STA !yoshi_body_top
    CLC
    ADC.w #$0200
    STA !yoshi_body_bot
.done16
    SEP #$20
.done
    RTS

PitchHead:                          ; reach, set, swing, release, follow
    %pitch_src(!gfx_yoshi_pitch_reach_head)
    %pitch_src(!gfx_yoshi_pitch_set_head)
    %pitch_src(!gfx_yoshi_pitch_swing_head)
    %pitch_src(!gfx_yoshi_pitch_release_head)
    %pitch_src(!gfx_yoshi_pitch_follow_head)
PitchBody:
    %pitch_src(!gfx_yoshi_pitch_reach_body)
    %pitch_src(!gfx_yoshi_pitch_set_body)
    %pitch_src(!gfx_yoshi_pitch_swing_body)
    %pitch_src(!gfx_yoshi_pitch_release_body)
    %pitch_src(!gfx_yoshi_pitch_follow_body)
endif

; The throw pose (a stand-in until Yoshi's own frames, design/eggs.md "Throw pose"): from the THROW state to 6 frames
; into RECOVER Yoshi's head shows his open mouth, the head of his tongue-up frame 6 (YoshiHeadTiles[6] = 4 ->
; SprTilemap tile $2A, bank_01.asm:14810-14811 and :4148-4160). Only over his plain head (tile $00, source $8500)
; or his rising head (tile $0C, $8680): a turn or a tongue frame stays. The head's dynamic source is
; DynGfxTilePtr+6 / +$10 (top / bottom row, bank $7E), set by HandleOffYoshi in this frame's sprite loop
; (bank_01.asm:14838-14897), frozen frames too, and uploaded by the NMI (MarioGFXDMA, bank_00.asm:4551-4608), as
; the flutter's kick does for the body (uberasm/gamemode/flutter.asm). A freeze holds the RECOVER timer, so the
; pose holds through a hitstop.
ThrowPose:
    LDA $187A|!addr
    BEQ .done
    LDA !eg_aim
    CMP #!ega_throw
    BEQ .open
    CMP #!ega_recover
    BNE .done
    LDA !eg_timer
    CMP.b #!eg_recover_frames-!eg_pose_tail+1
    BCC .done
.open
    REP #$20
    LDA !yoshi_head_top
    CMP.w #$8500
    BEQ +
    CMP.w #$8680
    BNE ++
+   LDA.w #!eg_pose_head
    STA !yoshi_head_top
    CLC
    ADC.w #$0200
    STA !yoshi_head_bot
++  SEP #$20
.done
    RTS

Scan:
    STZ $05
    STZ $0E
    LDX.b #!sprite_slots-1
-   JSR IsLineEgg
    BCS +
    INC $05
    LDY !1594,x
    BEQ ++
    CPY.b #!eg_max+1
    BCS ++
    LDA !1528,x
    STA !eg_save_c-1,y
++  LDA !eg_trail_i
    SEC
    SBC !151C,x
    AND.b #!eg_trail_n-1
    PHX
    TAX
    LDA.l !eg_trail_f,x
    PLX
    AND #$01                        ; the air flag (bit 1 is the pipe's)
    ORA $0E
    STA $0E
+   DEX
    BPL -
    LDA !eg_respawn
    BNE +
    JSR SaveHeld
+   LDA $05
    CMP !eg_count
    BEQ .ok
    STA !eg_count
    STZ $05
    LDX.b #!sprite_slots-1
-   JSR IsLineEgg
    BCS +
    INC $05
    LDA $05
    STA !1594,x
+   DEX
    BPL -
.ok
    RTS

; the carried count = the line, plus a held egg at its end (it comes along too)
SaveHeld:
    LDA $05
    STA !eg_save_n
    LDX !eg_held
    BEQ .done
    DEX
    LDA !14C8,x
    CMP #$08
    BNE .done
    LDA !C2,x
    CMP.b #!egs_held
    BNE .done
    LDY $05
    CPY.b #!eg_max
    BCS .done
    LDA !1528,x
    STA !eg_save_c,y
    INC !eg_save_n
.done
    RTS

; carry clear when slot X holds an egg in the line (as pixi/sprites/egg.asm IsLineEgg)
IsLineEgg:
    LDA !14C8,x
    CMP #$08
    BNE .no
    LDA !7FAB10,x
    AND #$08
    BEQ .no
    LDA !7FAB9E,x
    CMP.b #!egg_sprite
    BNE .no
    LDA !C2,x
    CMP.b #!egs_line
    BNE .no
    CLC
    RTS
.no
    SEC
    RTS
