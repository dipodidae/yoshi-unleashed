; =============================================================================
; Yoshi Unleashed: the egg (PIXI normal sprite, runs on the SA-1)     pixi/list.txt, cfg: egg.cfg
; Spec: design/eggs.md ("The line", "Loose eggs"); rules: design/pillars.md "Egg rules". Never placed in a level:
; src/eggs/swallow.asm spawns it (state NEW) when Yoshi swallows an enemy. States (!C2, shared/eggs.asm):
;   NEW   -> joins the line at the back on its first frame
;   LINE  -> stands on the trail sample `delay` samples behind Yoshi (uberasm/gamemode/eggs.asm writes the trail)
;   LOOSE -> popped off a full line or dropped when Yoshi is gone: gravity, gone after 255 frames (blinking for the
;            last 64), taken back into the line when Yoshi touches it after its first 32 frames
;   HELD  -> the front egg took an egg-button press (uberasm/gamemode/eggs.asm main: sets !eg_press): it goes up to
;            Yoshi's hand (the tip of his snout until his own pitcher frames are in: !eg_pitcher, design/eggs.md
;            "Hold and throw") and runs the aim (WINDUP 5, AIM until A, THROW 4: the swing) with Yoshi's Island's
;            cursor; a cancel puts it back at the end of the line
;   THROWN -> flies at $7F through the cursor, no gravity; ricochets (3, green -> yellow -> red) and breaks on the
;            4th surface; kills the first enemy it touches (prize by colour) and breaks; hits blocks as a kicked
;            shell does, takes coin tiles, catches the first item it touches for Mario (design/eggs.md "Blocks and
;            items")
; Line edits (Join, Leave, Pop) happen only here, in the sprite loop. !eg_count is the line's length; positions
; 1..count are kept dense; uberasm/gamemode/eggs.asm end: renumbers the line if a slot vanished under it.
; CFG (PIXI README "CFG Files"): type 01 custom, acts like $36 (unused), tweakers 1656 1662 166E 167A 1686 190F =
;   00: object clipping 0, not stompable          00: sprite clipping 0 (12x10 at 2,3: bank_03.asm:6901-6932)
;   3B: page 1, palette 5, no fireball ($10) or cape ($20) kills; Graphics writes its own palette per colour
;   82: no default Mario interaction ($80, bank_01.asm:5424-5425), star-immune ($02, :5435-5437)
;   29: inedible ($01: the tongue bonks, bank_01.asm:15806-15808), no vanilla sprite contact ($08, :4859-4863),
;       not turned into a coin at the goal ($20)
;   42: not erased at the goal ($02: TriggerGoalTape erases every sprite left without it, bank_00.asm:14154-14159,
;       so the line walks through the goal with Yoshi), not turned into a coin by a silver POW ($40)
; Art: vanilla's Yoshi egg, page 1 tile $00 of GFX13, in the palettes vanilla's coloured eggs take (5 green, 2 yellow,
; 4 red), and vanilla's shell pieces; a switch room gets a copy at $02 (uberasm/level/egg_gfx.asm, design/eggs.md).
; =============================================================================
incsrc "../shared/eggs.asm"

print "INIT ",pc
    RTL

print "MAIN ",pc
    PHB
    PHK
    PLB
    JSR Main
    PLB
    RTL

Main:
    LDA !14C8,x
    CMP #$08
    BNE .return
    LDA $9D                         ; frozen: the egg holds still and keeps drawing
    BNE .frozen
    LDA !C2,x
    JSL $0086DF                     ; ExecutePtr (SMW_U.sym), the state's routine ends in RTS
    dw New
    dw Line
    dw Held
    dw Thrown
    dw Loose
.frozen
    LDA !C2,x
    CMP #!egs_line                  ; a pipe entry freezes the game ($9D, bank_00.asm:13237), but the line follows Yoshi
    BNE +                           ; into the pipe ($71 = 5 or 6: a horizontal or vertical pipe, as eggs.asm PipeBit)
    LDA $71
    SEC
    SBC #$05
    CMP #$02
    BCS +
    JMP Line
+   LDA !C2,x
    CMP #!egs_held
    BNE +
    JMP HeldGraphics
+   JMP Graphics
.return
    RTS

; --- NEW: join the line at the back, starting at Yoshi (delay 1), and slide back from there
New:
    LDA $18E2|!addr                 ; YoshiIsLoose = last frame's CurrentYoshiSlot (bank_01.asm:119-121)
    BNE +
    JSR MakeLoose                   ; Yoshi is gone already
    JMP Graphics
+   LDA #!eg_new_delay
    STA !151C,x
    LDA #!eg_lay_frames             ; laid: it hops out of Yoshi's back (Hop), with a puff there and its sound (Line)
    STA !1558,x
    JSR LayPuff
    JSR Join
    ; fall through: it follows from this frame on

; --- LINE: ease the delay toward the target of the line position, stand on that trail sample
Line:
    LDA $18E2|!addr
    BNE +
    JMP Drop
+   LDA !eg_press                   ; the front egg takes an egg-button press
    BEQ +
    LDA !1594,x
    CMP #$01
    BNE +
    JSR CanAim
    BCS +
    JMP Take
+   LDY !1594,x
    LDA Targets,y
    LDY !eg_platform                ; on a sprite platform every egg bunches at Yoshi (YI)
    BEQ +
    LDA #$01
+   CMP !151C,x
    BEQ .follow
    BCS .back
    DEC !151C,x                     ; one sample a frame toward the target
    BRA .follow
.back
    INC !151C,x
.follow
    JSR TrailPos
    LDA !1558,x                     ; a laid egg's "Egg laid", 9 frames after the gulp: after the gulp's first note
    CMP #!eg_lay_sound_at
    BNE +
    LDA $9D                         ; (a frozen frame holds the timer: not again)
    BNE +
    LDA #!eg_sfx_laid
    STA $1DF9|!addr
+   JMP Graphics

Targets:                            ; target delay in samples by line position 0-6 (YI $03B778 / 2, design/eggs.md)
    db 1,12,22,32,42,52,62

; position = trail[(newest - delay) & 127] (uberasm/gamemode/eggs.asm end: writes the samples)
TrailPos:
    LDA !eg_trail_i
    SEC
    SBC !151C,x
    AND.b #!eg_trail_n-1
    ASL
    PHX
    TAX
    LDA.l !eg_trail_x,x
    STA $00
    LDA.l !eg_trail_x+1,x
    STA $01
    LDA.l !eg_trail_y,x
    STA $02
    LDA.l !eg_trail_y+1,x
    PLX
    STA !14D4,x
    LDA $02
    STA !D8,x
    LDA $01
    STA !14E0,x
    LDA $00
    STA !E4,x
    RTS

; --- Yoshi is gone: the whole line drops (after YI's drop-everything, design/eggs.md "Loose eggs")
Drop:
    LDA !1594,x
    PHA
    JSR Leave
    JSR MakeLoose
    LDA.b #!eg_pop_yspeed
    STA !AA,x
    PLA
    ASL #3                          ; 8 per line position, away from Mario
    STA $00
    LDA !E4,x
    SEC
    SBC $94
    LDA !14E0,x
    SBC $95
    BPL +
    LDA $00
    EOR #$FF
    INC A
    STA $00
+   LDA $00
    STA !B6,x
    JMP Graphics

; --- LOOSE: vanilla gravity and object contact; gone when !1540 runs out; Yoshi takes it back
Loose:
    LDA !1540,x                     ; the sprite engine counts it down (CODE_0180D2, bank_01.asm:143-166)
    BNE +
    STZ !14C8,x
    RTS
+   JSL $01802A                     ; UpdateSpritePos: gravity, move, object contact (bank_01.asm:2322-2364)
    LDA !1588,x
    AND #$04
    BEQ .air
    STZ !B6,x                       ; on the ground it stops; Y speed as SetSomeYSpeed__ (bank_01.asm:3577-3585)
    LDA #$00
    LDY !15B8,x
    BEQ +
    LDA #$18
+   STA !AA,x
.air
    LDA !1588,x
    AND #$03
    BEQ +
    STZ !B6,x
+   LDA !1588,x
    AND #$08
    BEQ +
    LDA !AA,x
    BPL +
    STZ !AA,x
+   JSR TakeBack
    JSR Graphics
    LDA #$00
    %SubOffScreen()
    RTS

TakeBack:
    LDA !154C,x                     ; not in its first 32 frames
    BNE .no
    LDY $18E2|!addr
    BEQ .no
    DEY
    JSL $03B69F                     ; GetSpriteClippingA: the egg (bank_03.asm:6981)
    PHX
    TYX
    JSL $03B6E5                     ; GetSpriteClippingB: Yoshi (bank_03.asm:7016)
    PLX
    JSL $03B72B                     ; CheckForContact (bank_03.asm:7051)
    BCC .no
    STZ !AA,x
    STZ !B6,x
    LDA #!eg_new_delay
    STA !151C,x
    JSR Join
    LDA #!eg_sfx_up
    STA $1DFC|!addr
.no
    RTS

; --- Line edits. X = the egg.

; join at the back; a full line pops its front egg first (YI $03BECE-$03BEFE)
Join:
    LDA !eg_count
    CMP #!eg_max
    BCC .room
    LDA #$01
    JSR FindPos
    BCS +
    PHX
    TYX
    JSR Pop
    PLX
+   LDA !eg_count                   ; no front egg found (the count was off): never more than 6
    CMP #!eg_max
    BCC .room
    LDA.b #!eg_max-1
    STA !eg_count
.room
    INC !eg_count
    LDA !eg_count
    STA !1594,x
    LDA #!egs_line
    STA !C2,x
    RTS

; the front egg pops off as a loose egg, away from Yoshi
Pop:
    JSR Leave
    JSR MakeLoose
    LDA.b #!eg_pop_yspeed
    STA !AA,x
    LDA.b #!eg_pop_xspeed
    STA $00
    LDY $18E2|!addr
    BEQ .set
    DEY
    LDA !E4,x
    SEC
    SBC !E4,y
    LDA !14E0,x
    SBC !14E0,y
    BPL .set
    LDA.b #$100-!eg_pop_xspeed
    STA $00
.set
    LDA $00
    STA !B6,x
    INC !eg_popped
    RTS

; leave the line: every egg behind moves up one (YI $03BF87)
Leave:
    LDA !1594,x
    BEQ .done
    STA $00
    STZ !1594,x
    LDA !eg_count
    BEQ +
    DEC !eg_count
+   LDY.b #!SprSize-1
.loop
    JSR IsLineEgg
    BCS .next
    LDA !1594,y
    CMP $00
    BCC .next
    BEQ .next
    DEC A
    STA !1594,y
.next
    DEY
    BPL .loop
.done
    RTS

MakeLoose:
    LDA #!egs_loose
    STA !C2,x
    LDA #!eg_loose_frames
    STA !1540,x
    LDA #!eg_loose_nograb
    STA !154C,x
    STZ !1594,x
    RTS

; Y = the line egg at position A (carry clear), carry set if none. Uses $0F.
FindPos:
    STA $0F
    LDY.b #!SprSize-1
-   JSR IsLineEgg
    BCS +
    LDA !1594,y
    CMP $0F
    BEQ .found
+   DEY
    BPL -
    SEC
    RTS
.found
    CLC
    RTS

; carry clear when slot Y holds an egg in the line
IsLineEgg:
    LDA !14C8,y
    CMP #$08
    BNE .no
    LDA !extra_bits,y
    AND #!CustomBit
    BEQ .no
    LDA !new_sprite_num,y
    CMP #!egg_sprite
    BNE .no
    LDA.w !C2|!dp,y
    CMP #!egs_line
    BNE .no
    CLC
    RTS
.no
    SEC
    RTS

; --- Drawing: one 16x16 egg, palette by colour; a loose egg blinks in its last 64 frames
EggProp:                            ; YXPPCCCT: green (palette 5), yellow (2), red (4), page 1 (design/eggs.md)
    db $0A|!eg_page, $04|!eg_page, $08|!eg_page

Graphics:
    %GetDrawInfo()                  ; Y = OAM index, $00/$01 = screen x/y; returns from Graphics when far off
    LDA !186C,x                     ; above or below the screen: no tile
    BNE .hide
    LDA !eg_gfx_tile                ; a room with no egg tiles (uberasm/level/egg_gfx.asm): an unseen egg, not a wrong one
    CMP #!eg_no_tile
    BEQ .hide
    LDA !C2,x
    CMP #!egs_loose
    BNE +
    LDA !1540,x
    CMP #!eg_loose_blink
    BCS +
    LDA $14
    AND #$02
    BNE .hide
+   LDA $00
    STA $0300|!Base2,y
    JSR Bob
    JSR Hop
    STA $0301|!Base2,y
    LDA !eg_gfx_tile                ; $00, or $02 in a switch palace room
    STA $0302|!Base2,y
    JSR Prio
    PHA
    PHX
    LDA !1528,x
    TAX
    LDA EggProp,x
    PLX
    ORA $01,s
    STA $0303|!Base2,y
    PLA
    TYA                             ; one 16x16 tile: its size byte by hand instead of FinishOAMWrite (cheaper): X
    LSR #2                          ; bit 8 = GetDrawInfo's off-the-edge flag !15A0
    TAY
    LDA !15A0,x
    ORA #$02
    STA $0460|!Base2,y
.hide
    RTS

; A = the screen y to draw at ($01): a line egg hops while Mario rides Yoshi along the ground (YI's eggs bob behind
; him, design/eggs.md "The line"): up to 2 px over 16 frames, each line position 4 frames behind the one in front, so
; a wave runs down the line. Drawing only: the egg's position stays the trail's. Keeps X and Y.
Bob:
    LDA !C2,x
    CMP #!egs_line
    BNE .flat
    LDA $187A|!addr
    BEQ .flat
    LDA $72                         ; in the air the trail's arc is motion enough
    BNE .flat
    LDA $7B                         ; standing: still
    BEQ .flat
    PHY
    LDA !1594,x
    ASL #2
    STA $0E
    LDA $14
    SEC
    SBC $0E
    AND #$0F
    LSR
    TAY
    LDA $01
    SEC
    SBC BobY,y
    PLY
    RTS
.flat
    LDA $01
    RTS

BobY:
    db 0, 1, 2, 2, 1, 0, 0, 0

; A = the screen y to draw at, lifted by a laid egg's hop out of Yoshi's back (design/eggs.md "Where eggs come from"):
; 8 px up and down over its first 16 frames (!1558 counts them down), drawing only. Keeps X and Y.
Hop:
    STA $0E
    LDA !1558,x
    BEQ .flat
    PHY
    TAY
    LDA $0E
    SEC
    SBC HopY,y
    PLY
    RTS
.flat
    LDA $0E
    RTS

HopY:                               ; by frames left, 1-16 (index 0 unused)
    db 0, 2, 4, 5, 6, 7, 8, 8, 8, 8, 8, 7, 6, 5, 4, 2, 0

; a puff of smoke (smoke sprite 1, $1B frames) where a new egg comes out: behind Yoshi (8 px back from his body row by
; his facing, `$157C`: 0 right). PIXI SpawnSmoke: offsets from this egg, which stands at him on its first frame.
LayPuff:
    LDY $18E2|!addr
    DEY
    LDA !157C,y
    TAY
    LDA LayPuffDX,y
    STA $00
    STZ $01
    LDA #$1B
    STA $02
    LDA #$01
    %SpawnSmoke()
    RTS

LayPuffDX:
    db -8, 8

; A = the egg's priority bits: the level's ($64), or $10 (OBJ priority 1, behind the foreground, as Yoshi in a pipe:
; bank_01.asm:14495-14504) for a line egg on a trail sample written in a pipe animation (uberasm/gamemode/eggs.asm
; PipeBit), so the eggs go into and come out of a pipe behind it. Keeps X and Y.
Prio:
    LDA !C2,x
    CMP #!egs_line
    BNE .level
    LDA !eg_trail_i
    SEC
    SBC !151C,x
    AND.b #!eg_trail_n-1
    PHX
    TAX
    LDA.l !eg_trail_f,x
    PLX
    AND #$02
    BEQ .level
    LDA #$10
    RTS
.level
    LDA $64
    RTS

; --- Aiming (design/eggs.md "Aiming and throwing"; Yoshi's Island bank0B.asm:15084-15566)

; carry clear when Yoshi can aim now: Mario rides him in a normal state, nothing in his mouth, tongue in and not
; about to come out
CanAim:
    LDA !eg_aim
    BNE .no
    LDA $187A|!addr
    BEQ .no
    LDA $71
    ORA $13FB|!addr
    ORA $1493|!addr
    ORA $18AC|!addr                 ; YoshiSwallowTimer: something in his mouth
    ORA $18AE|!addr                 ; YoshiStartEatTimer: 6 frames from Y to the tongue (bank_01.asm:15147-15150)
    BNE .no
    LDY $18E2|!addr
    BEQ .no
    DEY
    LDA !1594,y                     ; Yoshi's tongue state (bank_01.asm:15151-15157)
    BNE .no
    CLC
    RTS
.no
    SEC
    RTS

; the front egg leaves the line and comes up to Yoshi's mouth; the wind-up starts
Take:
    STZ !eg_press
    JSR Leave
    LDA #!egs_held
    STA !C2,x
    TXA
    INC A
    STA !eg_held
    LDA #!ega_windup
    STA !eg_aim
    LDA #!eg_windup_frames
    STA !eg_timer
    STZ !eg_down_t
    STZ !eg_buffer
    REP #$20
    STZ !eg_radius
    LDA.w #$10000-!eg_ang_step
    STA !eg_aspeed
    LDA.w #!eg_ang_start
    STA !eg_angle
    SEP #$20
    LDA $15                         ; Up held: the cursor starts at the top
    AND #$08
    BEQ +
    REP #$20
    LDA.w #!eg_ang_top
    STA !eg_angle
    SEP #$20
+   LDA #!eg_sfx_up
    STA $1DFC|!addr
    JSR StartRise
    JSR HeldPos
    JMP HeldGraphics

; HELD: cancels first, then the aim state's frame
Held:
    LDA $18E2|!addr                 ; Yoshi gone: it drops with the rest
    BNE +
    STZ !eg_aim
    STZ !eg_held
    JSR MakeLoose
    JMP Graphics
+   LDA !eg_cancel                  ; Y, or Down+A (uberasm/gamemode/eggs.asm main:)
    BNE .cancel
    LDA $187A|!addr
    BEQ .cancel
    LDA $71
    ORA $13FB|!addr
    ORA $1493|!addr
    BNE .cancel
    LDA !eg_aim
    CMP #!ega_aim
    BNE .down_done
    LDA $15                         ; Down held 8 frames cancels; Left/Right or no Down reset the count (YI)
    AND #$03
    BNE .down_reset
    LDA $15
    AND #$04
    BEQ .down_reset
    INC !eg_down_t
    LDA !eg_down_t
    CMP #!eg_cancel_down
    BCS .cancel
    BRA .down_done
.down_reset
    STZ !eg_down_t
.down_done
    JSR HeldPos
    LDA !eg_aim
    CMP #!ega_windup
    BEQ .windup
    CMP #!ega_aim
    BEQ .aim
    CMP #!ega_throw
    BEQ .throw
.cancel
    JSR Rejoin
    JMP Graphics
.windup
    LDA !eg_press                   ; a press now throws on the first aim frame
    BEQ +
    LDA #$01
    STA !eg_buffer
+   DEC !eg_timer
    BNE .draw
    LDA #!ega_aim                   ; the first aim frame already shows the cursor
    STA !eg_aim
.aim
    JSR Cursor
    LDA $14                         ; the cursor ticks, unless something else is on the port this frame
    AND.b #!eg_tick_mask
    BNE +
    LDA $1DF9|!addr
    BNE +
    LDA.b #!eg_sfx_tick
    STA $1DF9|!addr
+   LDA !eg_press
    ORA !eg_buffer
    BEQ .draw
    STZ !eg_buffer
    LDA #!ega_throw
    STA !eg_aim
    LDA #!eg_throw_frames
    STA !eg_timer
    BRA .draw
.throw
    JSR CursorPos                   ; the angle holds; the cursor moves with the egg
    DEC !eg_timer
    BNE .draw
    JMP Launch
.draw
    JMP HeldGraphics

; back at the end of the line (YI drops it at the mouth, where Yoshi takes it back: the same result)
Rejoin:
    STZ !eg_aim
    STZ !eg_held
    LDA #!eg_sfx_down
    STA $1DFC|!addr
    LDA #!eg_new_delay
    STA !151C,x
    JMP Join

; Yoshi's sprite position + (dx, dy) for a 16-wide egg (design/eggs.md "Hold and throw"). With the pitcher frames the
; point is in his head block, so it moves as vanilla moves the head by his frame `$1602` (from the standing frame's:
; YoshiHeadDispX - $0A across, YoshiPositionY + YoshiHeadDispY down; SMWDisX bank_01.asm:14818-14836, read at
; $01EE13 / $01EE47 / $01EE54 in the ROM) and mirrors with the head: about his sprite X + 8 (-dx) by his own facing
; `$157C`, which a turn flips halfway through (HandleOffYoshi, bank_01.asm:14838-14850), while Mario's `$76` flips on
; the press. Without them it mirrors about his head (4 - dx) by `$76`. In: $0C = dx, $0D = dy (8-bit signed, facing
; right). Out: $00 = X, $02 = Y (16-bit), A 8-bit. Changes $0C, $0D; keeps X.
EggAt:
    LDY $18E2|!addr
    DEY
if !eg_pitcher
    LDA !1602,y                     ; his frame, 0-12
    CMP #$0D
    BCS .mirror
    PHX
    TAX
    LDA.l $01EE13,x                 ; YoshiHeadDispX (facing right)
    SEC
    SBC #$0A
    CLC
    ADC $0C
    STA $0C
    LDA.l $01EE47,x                 ; YoshiPositionY
    CLC
    ADC.l $01EE54,x                 ; YoshiHeadDispY
    CLC
    ADC $0D
    STA $0D
    PLX
.mirror
    LDA !157C,y                     ; his facing: 0 right
    BEQ .at
    LDA #$00
    SEC
    SBC $0C
    STA $0C
else
    LDA $76                         ; PlayerDirection: 1 right
    BNE .at
    LDA #$04
    SEC
    SBC $0C
    STA $0C
endif
.at
    LDA $0C
    JSR Sext
    STA $00
    SEP #$20
    LDA !14E0,y
    XBA
    LDA !E4,y
    REP #$21
    ADC $00
    STA $00
    SEP #$20
    LDA $0D
    JSR Sext
    STA $02
    SEP #$20
    LDA !14D4,y
    XBA
    LDA !D8,y
    REP #$21
    ADC $02
    STA $02
    SEP #$20
    RTS

; the pitcher's set S and the release point R (shared/eggs.asm), as EggAt
SetPos:
    LDA.b #!eg_set_dx
    STA $0C
    LDA.b #$100+!eg_set_dy
    STA $0D
    JMP EggAt

RelPos:
    LDA.b #!eg_rel_dx
    STA $0C
    LDA.b #$100+!eg_rel_dy
    STA $0D
    JMP EggAt

; the wind-up's start: the egg's offset from the set, signed and clamped to +-127 px, into !1602 (X) and !160E (Y)
StartRise:
    JSR SetPos
    LDA !14E0,x
    XBA
    LDA !E4,x
    REP #$20
    SEC
    SBC $00
    JSR Clamp8
    SEP #$20
    STA !1602,x
    LDA !14D4,x
    XBA
    LDA !D8,x
    REP #$20
    SEC
    SBC $02
    JSR Clamp8
    SEP #$20
    STA !160E,x
    RTS

; A (16-bit, signed) clamped to -128..127
Clamp8:
    BMI .neg
    CMP.w #$0080
    BCC .ok
    LDA.w #$007F
    RTS
.neg
    CMP.w #$FF80
    BCS .ok
    LDA.w #$FF80
.ok
    RTS

; the held egg (design/eggs.md "Hold and throw"). WINDUP: at the set plus the wind-up's offset, halved every frame
; (from the press frame on: 1/2, 1/4 ... of the way from where it stood in the line) and 0 from the last wind-up
; frame, so it is in his hand when the cursor comes up. AIM: at the set. THROW: the swing's point for the timer (4 down
; to 1): on the fist over the top of his head, then forward to the release point (design/eggs.md frame list).
HeldPos:
    LDA !eg_aim
    CMP #!ega_throw
    BEQ .swing
    CMP #!ega_windup
    BNE .zero
    LDA !eg_timer
    CMP #$02
    BCC .zero
    LDA !1602,x                     ; signed halves (ASR: a negative offset ends at -1, cleared at the end)
    CMP #$80
    ROR
    STA !1602,x
    LDA !160E,x
    CMP #$80
    ROR
    STA !160E,x
    BRA .place
.zero
    LDA #$00
    STA !1602,x
    STA !160E,x
.place
    JSR SetPos
    LDA !1602,x
    JSR Sext
    CLC
    ADC $00
    SEP #$20
    STA !E4,x
    XBA
    STA !14E0,x
    LDA !160E,x
    JSR Sext
    CLC
    ADC $02
    SEP #$20
    STA !D8,x
    XBA
    STA !14D4,x
    RTS
.swing
    LDY !eg_timer
    LDA ThrowDX,y
    STA $0C
    LDA ThrowDY,y
    STA $0D
    JSR EggAt
    LDA $00
    STA !E4,x
    LDA $01
    STA !14E0,x
    LDA $02
    STA !D8,x
    LDA $03
    STA !14D4,x
    RTS

ThrowDX:                            ; the swing by THROW timer, set before it counts (index 0 unused): 4 and 3 show
if !eg_pitcher                      ; with the swing frame, 2 with release, 1 = the release point R (Launch, follow);
    db 0, !eg_rel_dx, 20, 12, 10    ; in the hand of each pitcher frame (design/eggs.md frame list; top-left from
else                                ; Yoshi, facing right). Without the frames it stays at the set, the tip of his
    db 0, !eg_rel_dx, !eg_set_dx, !eg_set_dx, !eg_set_dx ; snout
endif
ThrowDY:
if !eg_pitcher
    db 0, !eg_rel_dy, -14, -15, -13
else
    db 0, !eg_rel_dy, !eg_set_dy, !eg_set_dy, !eg_set_dy
endif

; A (8-bit, signed) -> A 16-bit, sign-extended (leaves A 16-bit)
Sext:
    REP #$20
    AND.w #$00FF
    CMP.w #$0080
    BCC +
    ORA.w #$FF00
+   RTS

; one aim frame of the cursor (YI bank0B.asm:15190-15314): lift for the first 6 frames, then the sweep (Up held:
; toward the top); then its position, then the radius grows
Cursor:
    REP #$20
    LDA $15-1                       ; Up held (byetudlr bit 3) in the high byte
    AND.w #$0800
    STA $0C
    LDA !eg_radius
    CMP.w #!eg_rad_lift
    BCS .sweep
    LDA.w #!eg_ang_lift
    LDY $0D
    BEQ +
    LDA.w #!eg_ang_top
+   JSR Toward
    BRA .pos
.sweep
    LDY $0D
    BEQ .free
    LDA.w #!eg_ang_top
    JSR Toward
    BRA .pos
.free
    LDA !eg_angle
    CLC
    ADC !eg_aspeed
    BMI .bottom
    CMP.w #!eg_ang_top+1
    BCC .store
    LDA.w #$10000-!eg_ang_step
    STA !eg_aspeed
    LDA.w #!eg_ang_top
    BRA .store
.bottom
    LDA.w #!eg_ang_step
    STA !eg_aspeed
    LDA.w #$0000
.store
    STA !eg_angle
.pos
    SEP #$20
    JSR CursorPos
    REP #$20
    LDA !eg_radius
    CMP.w #!eg_rad_max
    BCS +
    ADC.w #!eg_rad_step
    STA !eg_radius
+   SEP #$20
    RTS

; move the angle toward A by $C0 without passing it; the sweep goes on the way it moved (YI CODE_0BE403-0BE424).
; In: A 16-bit. Returns A 16-bit.
Toward:
    STA $00
    LDA !eg_angle
    CMP $00
    BEQ .there
    BCS .down
    CLC
    ADC.w #!eg_ang_step
    CMP $00
    BCC +
    LDA $00
+   STA !eg_angle
    LDA.w #!eg_ang_step
    STA !eg_aspeed
    RTS
.down
    SEC
    SBC.w #!eg_ang_step
    CMP $00
    BCS +
    LDA $00
+   STA !eg_angle
.there
    LDA.w #$10000-!eg_ang_step
    STA !eg_aspeed
    RTS

; $04 = the aim as a PIXI circle angle (0-$1FF clockwise from +X, screen Y down): YI index i = angle/64 - 64
; (bank0B.asm:15316-15326), up is positive, so facing right -i, facing left $100 + i. With the pitcher frames the
; facing is Yoshi's own (`$157C`), as for the egg in his hand and the release point R (EggAt): in a turn the cursor
; changes side once, with his head, halfway through. Keeps X.
AimAngle:
    REP #$20
    LDA !eg_angle
    LSR #6
    SEC
    SBC.w #$0040
if !eg_pitcher
    PHX
    LDX $18E2|!addr
    LDY !157C-1,x                   ; Yoshi's facing ($18E2 = his slot + 1): 0 right
    PLX
    CPY #$01
    BEQ +
else
    LDY $76
    BEQ +
endif
    EOR.w #$FFFF
    INC A
    BRA ++
+   CLC
    ADC.w #$0100
++  AND.w #$01FF
    STA $04
    SEP #$20
    RTS

; the cursor's centre = the release point's centre + min(48 + radius / 8, 72) px along the aim: the egg leaves Yoshi's
; hand there, so it flies through the cursor (design/eggs.md "Cursor")
CursorPos:
    JSR AimAngle
    REP #$20
    LDA !eg_radius
    LSR #3
    CLC
    ADC.w #!eg_dist_base
    CMP.w #!eg_dist_max
    BCC +
    LDA.w #!eg_dist_max
+   SEP #$20
    STA $06
    %CircleX()                      ; $07 = X offset
    %CircleY()                      ; $09 = Y offset
    JSR RelPos                      ; $00/$02 = R (it keeps $04-$0A)
    REP #$21
    LDA $00
    ADC.w #$0008
    ADC $07
    STA !eg_cx
    CLC
    LDA $02
    ADC.w #$0008
    ADC $09
    STA !eg_cy
    SEP #$20
    RTS

; LAUNCH: from the release point R, $7F along the aim (PIXI CircleX/Y with radius $7F), no gravity; the egg passes
; through the cursor
Launch:
    JSR RelPos
    LDA $00
    STA !E4,x
    LDA $01
    STA !14E0,x
    LDA $02
    STA !D8,x
    LDA $03
    STA !14D4,x
    JSR AimAngle
    LDA #!eg_speed
    STA $06
    %CircleX()
    LDA $07
    STA !B6,x
    %CircleY()
    LDA $09
    STA !AA,x
    LDA #!egs_thrown
    STA !C2,x
    STZ !1570,x
    LDA.b #!eg_trail_every-1
    STA !1504,x
    LDA #!ega_recover
    STA !eg_aim
    LDA #!eg_recover_frames
    STA !eg_timer
    STZ !eg_held
    INC !eg_thrown
    LDA #!eg_sfx_throw
    STA $1DF9|!addr
    JMP Graphics

; --- THROWN (design/eggs.md "A thrown egg"; moves like SMW's reflecting fireball, bank_03.asm:2023-2058)
Thrown:
    STZ $1868|!addr                 ; Map16TileHittable / Map16TileDestroy: the object routine sets them for a
    STZ $18A7|!addr                 ; block hit from below / from the side (bank_01.asm:2610-2632, :2656-2675)
    JSL $01801A                     ; UpdateYPosNoGvtyW
    JSL $018022                     ; UpdateXPosNoGvtyW
    JSL $019138                     ; object contact -> !1588 (bit 0 right, 1 left, 2 down, 3 up)
    JSR HitBlocks
    JSR TakeCoins
    STZ $0E                         ; a surface this frame
    LDA !1588,x
    AND #$01
    BEQ +
    LDA !B6,x
    BMI +
    BEQ +
    JSR FlipX
+   LDA !1588,x
    AND #$02
    BEQ +
    LDA !B6,x
    BPL +
    JSR FlipX
+   LDA !1588,x
    AND #$04
    BEQ +
    LDA !AA,x
    BMI +
    BEQ +
    JSR FlipY
+   LDA !1588,x
    AND #$08
    BEQ +
    LDA !AA,x
    BPL +
    JSR FlipY
+   LDA $0E
    BEQ .fly
    LDA !1570,x                     ; the 4th surface breaks it
    CMP #!eg_ricochets
    BCC +
    INC !eg_breaks
    JMP Break
+   INC !1570,x
    LDA !1528,x                     ; green -> yellow -> red
    CMP #$02
    BCS +
    INC !1528,x
+   LDA !1570,x                     ; the pings rise with the ricochets
    CLC
    ADC.b #!eg_sfx_ricochet-1
    STA $1DF9|!addr
.fly
    JSR HitSprites
    BCC +
    JMP Break
+   JSR Graphics
    JSR Trail
    LDA #$00
    %SubOffScreen()
    RTS

; the sparkle trail (design/eggs.md "Trail"): every 2nd frame of the flight, vanilla's star sparkle (minor extended
; sprite $05, CODE_028ED2 bank_02.asm:1907-1954: the invincible Mario's, spawned as CODE_0285C5 does, :686-700) at the
; egg's centre, shrinking from a sparkle to a dot over 20 frames; only into a free slot (never a busy one). !1504
; counts the frames down. Keeps X.
Trail:
    DEC !1504,x
    BPL .done
    LDA.b #!eg_trail_every-1
    STA !1504,x
    LDY.b #!MinorExtendedSize-1
-   LDA !minor_extended_num,y
    BEQ .found
    DEY
    BPL -
.done
    RTS
.found
    LDA.b #!eg_trail_sparkle
    STA !minor_extended_num,y
    LDA !B6,x                       ; 2 frames back along the flight (speed / 8 px), so it is behind the egg
    JSR Back
    CLC
    ADC !E4,x
    STA !minor_extended_x_low,y
    LDA !14E0,x
    ADC $00
    STA !minor_extended_x_high,y
    LDA !AA,x
    JSR Back
    CLC
    ADC !D8,x
    STA !minor_extended_y_low,y
    LDA !14D4,x
    ADC $00
    STA !minor_extended_y_high,y
    LDA #$00
    STA !minor_extended_x_speed,y
    STA !minor_extended_y_speed,y
    LDA.b #!eg_trail_frames
    STA !minor_extended_timer,y
    RTS

; A = 4 - speed / 8 (the sparkle's offset from the egg's top-left: its 8x8 centred 2 frames back), $00 = its high
; byte (sign). In: A = a speed in 1/16 px (signed). Keeps X, Y.
Back:
    CMP #$80
    ROR
    CMP #$80
    ROR
    CMP #$80
    ROR
    EOR #$FF
    SEC
    ADC #$04
    STZ $00
    BPL +
    DEC $00
+   RTS

FlipX:
    LDA !B6,x
    EOR #$FF
    INC A
    STA !B6,x
    INC $0E
    RTS

FlipY:
    LDA !AA,x
    EOR #$FF
    INC A
    STA !AA,x
    INC $0E
    RTS

; a functional block the object routine flagged (page 1 $111-$16D: ? blocks, turn and note blocks, ON/OFF switches)
; reacts as to a kicked shell from the side (bank_01.asm:3527-3546) or a thrown item from below (:3022-3053), through
; vanilla's own block code (CODE_00F160, bank_00.asm:12820); not again for 8 frames, and only on screen (as the shell)
HitBlocks:
    LDA !1FE2,x
    BNE .done
    LDA !15A0,x
    BNE .done
    LDA $18A7|!addr                 ; from the side: the contact point is in $98/$9A already (CODE_019425)
    BEQ .below
    LDA !1588,x                     ; its layer: $1588 bit 6
    AND #$40
    ASL #2
    ROL
    AND #$01
    STA $1933|!addr
    LDY #$00
    LDA $18A7|!addr
    JSL $00F160
    BRA .hit
.below
    LDA $1868|!addr
    BEQ .done
    LDA !E4,x                       ; the block above: the egg's X + 8, its Y & $F0 (bank_01.asm:3029-3040)
    CLC
    ADC #$08
    STA $9A
    LDA !14E0,x
    ADC #$00
    STA $9B
    LDA !D8,x
    AND #$F0
    STA $98
    LDA !14D4,x
    STA $99
    LDA !1588,x                     ; its layer: $1588 bit 5
    AND #$20
    ASL #3
    ROL
    AND #$01
    STA $1933|!addr
    LDY #$00
    LDA $1868|!addr
    JSL $00F160
.hit
    LDA #$08
    STA !1FE2,x
.done
    RTS

; a coin tile under the egg's centre is taken as Mario takes it (CODE_00F367, bank_00.asm:13131-13137): a coin
; (CODE_05B34A), the tile becomes air (GenerateTile $00BEB0 with $9C = 1), and a glitter (smoke sprite 5)
TakeCoins:
    LDA !E4,x
    CLC
    ADC #$08
    STA $9A
    LDA !14E0,x
    ADC #$00
    STA $9B
    LDA !D8,x
    CLC
    ADC #$08
    STA $98
    LDA !14D4,x
    ADC #$00
    STA $99
    STZ $1933|!addr
    %GetMap16()                     ; A = Map16 low byte, Y = page ($FF off the level)
    CMP #$2B
    BNE .done
    CPY #$00
    BNE .done
    LDA #$01
    STA $9C
    JSL $00BEB0
    JSL $05B34A
    STZ $00
    STZ $01
    LDA #$10
    STA $02
    LDA #$05
    %SpawnSmoke()
.done
    RTS

; the first item the egg touches is caught (it lands on Mario, whose own contact collects it), or the first hittable
; sprite dies like a star kill and pays the prize; carry set on either (the egg then breaks)
HitSprites:
    JSL $03B69F                     ; GetSpriteClippingA: the egg (it keeps $04-$07, $0A, $0B)
    LDY.b #!SprSize-1
.loop
    TYA
    CMP $15E9|!addr                 ; not itself (CurSpriteProcess)
    BEQ .next
    LDA !14C8,y
    CMP #$08
    BCC .next
    JSR IsItem
    BCC .touch
    JSR Hittable
    BCS .next
.touch
    PHX
    TYX
    JSL $03B6E5                     ; GetSpriteClippingB: the target
    PLX
    JSL $03B72B                     ; CheckForContact
    BCC .next
    JSR IsItem
    BCS +
    JSR Catch
    SEC
    RTS
+   JSR Kill
    SEC
    RTS
.next
    DEY
    BPL .loop
    CLC
    RTS

; carry clear when sprite Y is an item an egg catches: coins and power-ups (design/eggs.md "Blocks and items")
IsItem:
    LDA !extra_bits,y
    AND #!CustomBit
    BNE .no
    LDA !9E,y
    PHX
    LDX.b #ItemsEnd-Items-1
-   CMP Items,x
    BEQ .yes
    DEX
    BPL -
    PLX
.no
    SEC
    RTS
.yes
    PLX
    CLC
    RTS

Items:                              ; moving coin, mushroom, flower, star, feather, 1-up, flying red coin, flying 1-up,
    db $21,$74,$75,$76,$77,$78,$7E,$7F,$81 ; changing item
ItemsEnd:

; item Y lands on Mario's body (x, y + 16): his own contact with it collects it next frame, with vanilla's effects
Catch:
    LDA $94
    STA !E4,y
    LDA $95
    STA !14E0,y
    LDA $96
    CLC
    ADC #$10
    STA !D8,y
    LDA $97
    ADC #$00
    STA !14D4,y
    LDA #$00
    STA.w !AA|!dp,y
    STA.w !B6|!dp,y
    RTS

; carry clear when sprite Y is an enemy an egg kills: vanilla, not Yoshi or an item (NoHit), and either a few
; enemies with their own Mario contact (KillToo) or the star rule (default Mario contact, not star-immune:
; bank_01.asm:5424-5437). Others (Chucks, platforms, bosses) let it pass.
Hittable:
    LDA !extra_bits,y
    AND #!CustomBit
    BNE .no
    LDA !9E,y
    PHX
    LDX.b #NoHitEnd-NoHit-1
-   CMP NoHit,x
    BEQ .no_x
    DEX
    BPL -
    LDX.b #KillTooEnd-KillToo-1
-   CMP KillToo,x
    BEQ .yes_x
    DEX
    BPL -
    PLX
    LDA !167A,y
    AND #$82
    BNE .no
    CLC
    RTS
.yes_x
    PLX
    CLC
    RTS
.no_x
    PLX
.no
    SEC
    RTS

NoHit:                              ; Yoshi, his eggs and the goal, items and the like (design/eggs.md)
    db $35,$2C,$19,$2F,$3E,$45,$48,$4C,$53,$7E,$7F,$80
NoHitEnd:
KillToo:                            ; enemies with their own Mario contact: fish, Dry Bones, Bony Beetle, Wiggler, Rex,
    db $15,$16,$30,$31,$32,$86,$AB,$BF ; Mega Mole
KillTooEnd:

; sprite Y dies like a star kill (bank_01.asm:5438-5458): kick sound + contact star (CODE_01AB6F), 200 points
; (GivePoints, bank_02.asm:5917-5923), status 2, Y speed $D0, X speed $10 along the egg; then the egg's prize
Kill:
    LDA !B6,x
    PHA
    PHX
    TYX
    JSL $01AB6F
    LDA #$01
    JSL $02ACE5
    LDA #$02
    STA !14C8,x
    LDA #!eg_hit_yspeed
    STA !AA,x
    PLY                             ; Y = the egg
    PLA
    BMI +
    LDA.b #!eg_hit_xspeed
    BRA ++
+   LDA.b #$100-!eg_hit_xspeed
++  STA !B6,x
    TXA                             ; back to X = the egg, Y = the target
    PHY
    TAY
    PLX
    INC !eg_hits
    JSR Hitstop
    LDA !1528,x
    CMP #$01
    BNE +
    JMP CoinPop                     ; yellow: one coin, popping out of the enemy
+   CMP #$02
    BNE +
    PHY                             ; red: 2 bonus stars, capped at 99 (PlayerBonusStars, x = PlayerTurnLvl)
    LDY $0DB3|!addr
    LDA $0F48|!addr,y
    CLC
    ADC.b #!eg_stars
    CMP.b #!eg_stars_cap+1
    BCC ++
    LDA.b #!eg_stars_cap
++  STA $0F48|!addr,y
    PLY
    LDA #!eg_sfx_stars
    STA $1DFC|!addr
    ; and 4 spin-jump stars burst from the egg (CODE_07FC3B, bank_07.asm:1292-1336). SMW-066 bans it outside the
    ; sprite loop: here, inside the SA-1 one, ($CC)/($EE) point at this egg (tests/eggs/hit.lua counts the 4 stars)
    JSL $07FC3B                     ; asmlint-ok called inside the SA-1 sprite loop (SMW-066's condition)
    LDA $1887|!addr                 ; and the ground shakes: vanilla's 2 px shake (ScreenShakeTimer, bank_00.asm:
    CMP #!eg_shake_frames           ; 4513-4528), which counts down in frozen frames too
    BCS +
    LDA #!eg_shake_frames
    STA $1887|!addr
+   RTS

; a kill freezes the game for !eg_hitstop_frames (TASTE.md "Impact"; screwloose's kill hitstop): sprites, animation
; and timers ($9D) and the player routine ($13FB, so the player code does not rewrite $9D: bank_00.asm:7898-7900);
; sprites after this one in the loop already hold this frame. uberasm/gamemode/eggs.asm main: sets both again on
; every frozen frame (Yoshi clears $13FB each frame), counts down and lets go. Only for an egg on screen and when
; nothing else holds the game ($9D, $13FB, an animation $71, the goal $1493), so letting go restores 0.
Hitstop:
    LDA !15A0,x                     ; an egg past the screen's edge (GetDrawInfo's flags): a kill nobody sees
    ORA !186C,x
    ORA $9D
    ORA $13FB|!addr
    ORA $71
    ORA $1493|!addr
    BNE +
    LDA.b #!eg_hitstop_frames+1     ; main: lets go at the start of the 4th frame after this one
    STA !eg_hitstop
    LDA #$01
    STA $9D
    STA $13FB|!addr
+   RTS

; the yellow egg's coin pops out of enemy Y as from a ? block (CODE_028A66, bank_02.asm:1319-1349): a spinning coin
; 16 px above it, rising at $D0, with vanilla's coin (CODE_05B34A, bank_05.asm:3562-3570: +1 coin and its sound).
; Spinning coin 1 = vanilla's (PIXI asm/spinningcoin.asm `Fix`); 4 slots, the oldest taken when all are busy
; (CoinSpriteSlotIdx $1865, rammap.asm:1832). Keeps X.
CoinPop:
    PHX
    LDX #$03
-   LDA !spinning_coin_num,x
    BEQ .found
    DEX
    BPL -
    DEC $1865|!addr
    BPL +
    LDA #$03
    STA $1865|!addr
+   LDX $1865|!addr
.found
    JSL $05B34A
    LDA #$01
    STA !spinning_coin_num,x
    LDA !E4,y
    STA !spinning_coin_x_low,x
    LDA !14E0,y
    STA !spinning_coin_x_high,x
    LDA !D8,y
    SEC
    SBC #$10
    STA !spinning_coin_y_low,x
    LDA !14D4,y
    SBC #$00
    STA !spinning_coin_y_high,x
    LDA #$00                        ; layer 1: LayerProcessing ($1933) is 0 in the sprite loop
    STA !spinning_coin_layer,x
    LDA #$D0
    STA !spinning_coin_y_speed,x
    PLX
    RTS

; the egg breaks: 4 shell pieces as the hatching Yoshi egg spawns them (CODE_01F7C8, bank_01.asm:16090-16143); in a
; room with no egg tiles none (vanilla's minor extended sprite $03 would draw that room's own OBJ $16F), only the crack
Break:
    LDA !eg_gfx_tile
    CMP #!eg_no_tile
    BNE +
    JMP .crack
+   LDA !E4,x
    STA $00
    LDA !14E0,x
    STA $01
    LDA !D8,x
    STA $02
    LDA !14D4,x
    STA $03
    PHX
    LDY #$03
    LDX.b #!MinorExtendedSize-1
.find
    LDA !minor_extended_num,x
    BEQ .found
.next
    DEX
    BPL .find
    DEC $185D|!addr                 ; MinExtSpriteSlotIdx: no free slot, take the oldest (as vanilla)
    BPL +
    LDA.b #!MinorExtendedSize-1
    STA $185D|!addr
+   LDX $185D|!addr
.found
    LDA.b #!eg_shell
    STA !minor_extended_num,x
    LDA $00
    CLC
    ADC ShellDX,y
    STA !minor_extended_x_low,x
    LDA $01
    ADC #$00
    STA !minor_extended_x_high,x
    LDA $02
    CLC
    ADC ShellDY,y
    STA !minor_extended_y_low,x
    LDA $03
    ADC #$00
    STA !minor_extended_y_high,x
    LDA ShellYSpeed,y
    STA !minor_extended_y_speed,x
    LDA ShellXSpeed,y
    STA !minor_extended_x_speed,x
    TYA
    ASL #6
    ORA #$28
    STA !minor_extended_timer,x
    DEY
    BPL .next
    PLX
.crack
    LDA $1DFC|!addr                 ; a hit's prize sound (coin, stars) queued this frame wins
    BNE +
    LDA #!eg_sfx_break
    STA $1DFC|!addr
+   STZ !14C8,x
    RTS

ShellDY:                            ; DATA_01F82D..F839 (bank_01.asm:16146-16156)
    db $00,$00,$08,$08
ShellDX:
    db $00,$08,$00,$08
ShellYSpeed:
    db $E8,$E8,$F4,$F4
ShellXSpeed:
    db $FA,$06,$FD,$03

; the held egg and, while aiming or throwing, the cursor
HeldGraphics:
    %GetDrawInfo()
    LDA !eg_gfx_tile                ; a room with no egg tiles: only the cursor
    CMP #!eg_no_tile
    BEQ .cursor
    LDA $00
    STA $0300|!Base2,y
    LDA $01
    STA $0301|!Base2,y
    LDA !eg_gfx_tile                ; $00, or $02 in a switch palace room
    STA $0302|!Base2,y
    PHX
    LDA !1528,x
    TAX
    LDA EggProp,x
    PLX
    ORA $64
    STA $0303|!Base2,y
    TYA
    LSR #2
    TAY
    LDA !15A0,x
    ORA #$02
    STA $0460|!Base2,y
.cursor
    LDA !eg_aim
    CMP #!ega_aim
    BCC +
    JSR DrawCursor
+   RTS

; the cursor: YI's X as 4 flipped 8x8 quarters (OBJ $069, palette 4 / 2) around (!eg_cx, !eg_cy), in their
; own MaxTile allocation, in front (SA-1 Pack docs/maxtile.html "maxtile_get_slot": AXY 16-bit, Y = count, A =
; priority 0; carry set = ok; $3100 tile pointer, $3102 size pointer, both in bank $40; screwloose screw_hud.asm
; draws the same way). Scratch: $00/$02 top-left on screen, $04/$06 a quarter, $08 tile, $09 YXPPCCCT, $0A size,
; $0B the blink's palette flip, $0C size pointer, $0E tile pointer. The cursor blinks red / yellow every 4 frames and
; its arms pulse 1 px out every 8 (design/eggs.md "Cursor").
DrawCursor:
    PHX
    REP #$30
    LDA.w #$0000
    LDY.w #$0004
    JSL $0084B0
    BCC .done
    LDA $3100
    STA $0E
    LDA $3102
    STA $0C
    LDA !eg_cx
    SEC
    SBC $1A
    SEC
    SBC.w #$0008
    STA $00
    LDA !eg_cy
    SEC
    SBC $1C
    SEC
    SBC.w #$0008
    STA $02
    SEP #$20                        ; the blink: palette 4 (red) and 2 (yellow) swap every 4 frames ($0B: the flip)
    LDA $14
    AND #$04
    BEQ +
    LDA.b #!eg_cursor_prop^!eg_cursor_blink
+   STA $0B
    REP #$20
    LDY.w #$0000                    ; the pulse: every 8 frames the arms step 1 px out (the tables' second half)
    LDA $14
    AND.w #$0008
    BEQ .quarter
    LDY.w #$0008
.quarter
    LDA $00
    CLC
    ADC.w QuarterX,y
    STA $04
    LDA $02
    CLC
    ADC.w QuarterY,y
    STA $06
    SEP #$20
    LDA.b #!eg_cursor_tile
    STA $08
    LDA.w QuarterProp,y
    ORA $64
    EOR $0B
    STA $09
    STZ $0A
    JSR PutTile
    REP #$20
    INY
    INY
    TYA
    AND.w #$0007
    BNE .quarter
.done
    SEP #$30
    PLX
    RTS

QuarterX:                           ; top-left, top-right, bottom-left, bottom-right; then 1 px out (the pulse)
    dw 0, 8, 0, 8, -1, 9, -1, 9
QuarterY:
    dw 0, 0, 8, 8, -1, -1, 9, 9
QuarterProp:                        ; palette 4, page 0; top-left as drawn, then X, Y and both flips
    dw !eg_cursor_prop, !eg_cursor_prop|$40, !eg_cursor_prop|$80, !eg_cursor_prop|$C0
    dw !eg_cursor_prop, !eg_cursor_prop|$40, !eg_cursor_prop|$80, !eg_cursor_prop|$C0

; one OAM entry: $04/$06 screen x/y (16-bit), $08 tile, $09 YXPPCCCT, $0A size; off screen (x -16..255, y -16..$DF are
; drawn) it is parked at y $F0. A 8-bit, X/Y 16-bit; keeps Y. (screwloose uberasm/level/screw_hud.asm PutTile)
PutTile:
    REP #$20
    LDA $06
    CLC
    ADC.w #$0010
    CMP.w #$00F0
    BCS .hide
    LDA $04
    CLC
    ADC.w #$0010
    CMP.w #$0110
    BCS .hide
    SEP #$20
    LDX $0E
    LDA $04
    STA $400000,x
    LDA $06
    STA $400001,x
    LDA $08
    STA $400002,x
    LDA $09
    STA $400003,x
    LDA $05
    AND #$01
    ORA $0A
    BRA .size
.hide
    SEP #$20
    LDX $0E
    LDA #$F0
    STA $400001,x
    LDA $0A
.size
    LDX $0C
    STA $400000,x
    REP #$20
    INC $0C
    LDA $0E
    CLC
    ADC.w #$0004
    STA $0E
    SEP #$20
    RTS
