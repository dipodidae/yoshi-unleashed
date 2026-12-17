; =============================================================================
; CODE: the ground pound (design/pound.md; numbers: design/pillars.md "Pound rules")
; Address:  $B28008- (SNES, SA-1 sa1rom), after bank $B2's RATS tag (src/rats.asm)
; Does:     PoundPhysics runs first in FlutterPhysics (src/flutter/physics.asm, the CODE_00D7E4 hook), on the SA-1
;           inside the player code, after this frame's position and block code (bank_00.asm:8897-8951): the trigger,
;           Yoshi's Island's 13 states, the freeze and drop speeds, the landing. PoundBounce ends a pound on a bounce
;           (FlutterBounce, the BoostMarioSpeed hook).
; Space:    FREESPACE.md row $B28000-$B2FFFF
; =============================================================================
incsrc "../../shared/pound.asm"
incsrc "../../shared/flutter.asm"
incsrc "../../shared/eggs.asm"

!addr = $6000                       ; SA-1: $0100-$1FFF lives at $6100-$7FFF (packs/smw/RAM.md "SA-1 column")

; SA-1 sprite tables (UberASMTool21/asm/base/uber_defines.asm:242-251)
!spr_1594   = $3360                 ; Yoshi's tongue state (0 = in)
!spr_15ac   = $338C                 ; Yoshi's turn timer (16 frames, HandleOffYoshi turns him at 8)
!spr_157c   = $3334                 ; facing: 0 right
!spr_15ea   = $33A2                 ; OAM index (CODE_01EF18 leaves his body's there)

org $B28008

; In: A, X, Y 8-bit; DB = $00; D = $3000. JSL'd first thing by FlutterPhysics. Out: carry set = the pound set this
; frame's speeds (the caller leaves by JML $00D7A4, Return00D7A4: no vanilla gravity, no fall cap); carry clear = the
; flutter and vanilla physics go on (states 8-12 keep $7B at 0).
PoundPhysics:
    LDA $187A|!addr                 ; riding Yoshi, normal player state ($71: ProcessPlayerAnimation runs CODE_00D7E4
    BEQ .no                         ; in YoshiWingsAni too, bank_00.asm:8285, :8299), no cape flight, no wings
    LDA $71                         ; (Yoshi's !1410 for this frame: bank_01.asm:14525-14527)
    ORA $1407|!addr
    BNE .no
    LDA $141E|!addr
    CMP #$02
    BCS .no
    LDA !pd_state
    BNE Active
    JMP Trigger
.no
    LDA !pd_state
    BEQ +
    LDA $187A|!addr
    BEQ .ride
    LDA.b #!pde_halt
    BRA .end
.ride
    LDA.b #!pde_ride
.end
    JSR End                         ; (a held Down latches)
    CLC
    RTL
+   LDA $15                         ; no count; Down held latches (as on the ground), so it never runs on into a pound
    AND #$04                        ; once the ride, the animation or the flight is over
    BEQ +
    LDA.b #!pd_latched
+   STA !pd_count
    CLC
    RTL

; states 1-12 (Yoshi's Island's $0BC8A6, design/pound.md "One frame of the pound")
Active:
    CMP.b #!pds_hang                ; the drop has landed: the tiles under his feet, then the impact
    BNE .landing
    LDA !pd_timer
    BNE .tick
    LDA $72
    BNE .tick
    JSR Land
    BCS .tick                       ; drilled through: the drop goes on
    JSR Impact
    BRA Ground
.landing
    BCC .tick                       ; the flip and the hang
    LDA $72                         ; airborne again in the landing (a note block, a springboard, a kept jump): over
    BEQ .tick
    LDA.b #!pde_bounce
    JSR End
    CLC
    RTL
.tick
    LDA !pd_timer
    BEQ .advance
    DEC !pd_timer
    BNE Speeds
.advance
    LDA !pd_state
    CMP.b #!pds_hang
    BCC .next                       ; 1-6: the next flip state
    BEQ Speeds                      ; 7 with the hang over: the drop, until the landing above
    CMP.b #!pds_free
    BCC .next                       ; 8-11: the landing
    LDA $15                         ; 12: Down alone keeps him planted; anything else gives the pad back
    AND #$0F
    CMP #$04
    BEQ Speeds
    LDA.b #!pde_land
    JSR End
    CLC
    RTL
.next
    INC A
    STA !pd_state
    TAX
    LDA.l Times,x
    STA !pd_timer
Speeds:
    LDA !pd_state
    CMP.b #!pds_hang
    BCC Freeze
    BNE Ground
    LDA !pd_timer
    BNE Freeze
    STZ $7B                         ; the drop: straight down at $7F, no sideways speed
    LDA.b #!pd_speed
    STA $7D
    JSR Sparkle
    SEC
    RTL

Freeze:                             ; the flip and the hang: Yoshi stops dead
    STZ $7B
    STZ $7D
    SEC
    RTL

Ground:                             ; the landing: vanilla's ground physics, no slide
    STZ $7B
    CLC
    RTL

; frames per state, index = the new state (YI $0AEA94; state 1 gets its 3 from the trigger)
Times:
    db $00,$03,$03,$02,$02,$02,$02,$08,$00,$01,$01,$02,$01

; state 0: Yoshi's Island's trigger ($0BDFE5): Down alone on 8 airborne frames in a row
Trigger:
    LDA $72
    BNE .air
    LDA $15                         ; on the ground: Down held latches until it is let go
    AND #$04
    BEQ .zero
.latch
    LDA.b #!pd_latched
    STA !pd_count
    CLC
    RTL
.zero
    STZ !pd_count
.wait
    CLC
    RTL
.air
    LDA $18AC|!addr                 ; YoshiSwallowTimer: something in his mouth; YoshiStartEatTimer: the tongue on its
    ORA $18AE|!addr                 ; way (bank_01.asm:15147-15157)
    BNE .zero
    LDX $18E2|!addr                 ; YoshiIsLoose: Yoshi's slot + 1 (the sprite loop runs after the player code)
    BEQ .zero
    LDA !spr_1594-1,x               ; his tongue out
    BNE .zero
    LDA !eg_aim                     ; an egg aimed: no count, and Down held latches, so the 8 frames of Down that
    BEQ +                           ; cancel an aim never run on into a pound
    LDA $15
    AND #$04
    BNE .latch
    BRA .zero
+   LDA $15                         ; Down held, Left/Right not (byetUDLR: $15 bit 2 Down, bits 0-1 Right/Left)
    AND #$07
    CMP #$04
    BNE .zero
    LDA !pd_count
    CMP.b #!pd_latched
    BEQ .wait
    CMP.b #!pd_hold
    BCS +
    INC A
    STA !pd_count
    CMP.b #!pd_hold
    BCC .wait
+   LDA !spr_15ac-1,x               ; in a turn: wait for its end (its first frames would show his turning head)
    BNE .wait
    LDA #$01                        ; fire: state 1 for 3 frames, Yoshi stops dead
    STA !pd_state
    LDA #$03
    STA !pd_timer
    STZ $7B
    STZ $7D
    LDA.b #!pd_air                  ; falling, as vanilla says once $7D is no longer negative (rising $0B, takeoff $0C)
    STA $72
    STZ !fl_st                      ; a running flutter ends (its kick stops); the landing arms it again
    STZ !pd_buffer
    STZ !pd_spark
    STZ !pd_ends
    INC !pd_started
    LDA.b #!pd_sfx_flip
    STA $1DF9|!addr
    SEC
    RTL

; the drop's first landed frame ($72 = 0): the tiles under his feet (design/pound.md "Landing"). Out: carry set =
; nothing holds him any more (every tile under him shattered or air, no sprite platform): the drop goes on.
Land:
    STZ !pd_drill                   ; turn blocks shattered (not in $00-$0F: the block routines below use them)
    STZ !pd_held                    ; a foot still held up by a tile
    LDA $5B                         ; layer 1 has no interaction here (ScreenMode bit 6, bank_00.asm:11765-11768)
    AND #$40
    BNE .landed
    LDA #$05                        ; Yoshi's feet: the riding interaction points 4 and 5, Mario + (5, $30) and
    JSR Foot                        ; (11, $30) (PlayerX/YHitboxPoints, bank_00.asm:11671-11704; NormalCollision
    LDA #$0B                        ; adds $30 on Yoshi, :12042-12055)
    JSR Foot
    LDA !pd_drill
    BEQ .landed                     ; nothing shattered: a plain landing
    LDA $1471|!addr                 ; a sprite platform, or a tile still under a foot, holds him
    ORA !pd_held
    BNE .landed
    LDA.b #!pd_air                  ; drilled through: in the air again, the drop goes on
    STA $72
    SEC
    RTS
.landed
    CLC
    RTS

; the tile under one foot, Mario + (A, $30) on layer 1. A turn block shatters; a block that reacts to a head-bump
; but not to a landing is hit from above; any other page-1 tile holds him up (!pd_held).
Foot:
    REP #$20
    AND.w #$00FF
    CLC
    ADC $94                         ; PlayerXPosNext
    STA $9A                         ; TouchBlockXPos
    LDA $96                         ; PlayerYPosNext
    CLC
    ADC.w #$0030
    STA $98                         ; TouchBlockYPos
    SEP #$20
    LDA $5B                         ; layer 1, a vertical level or not (TempScreenMode, as the block code's layer-1
    AND #$01                        ; pass sets it: bank_00.asm:11764-11767)
    STA $8E
    PHK                             ; GetBlockAtTouchPos ($00F461, bank_00.asm:13285-13287, Lunar Magic's level size
    PEA.w .ret-1                    ; patch inside) ends in RTS: it returns through the RTL at $0084CF (as SA-1 Pack
    PEA.w $84CF-1                   ; calls bank 00 routines: boost/level_mode.asm:63-65)
    JML $00F461
.ret
    CMP #$01                        ; A = the page (high byte), Y = the tile (Map16TileNumber, remapped)
    BNE .none
    CPY #$1E                        ; $11E: a turn block
    BEQ .turn
    CPY #$FB                        ; $1FB-$1FF: lava
    BCS .none
    CPY #$11                        ; $111-$12D: functional blocks (HandleFunctionalBlockByID, :12839)
    BCC .held
    CPY #$2E
    BCS .held
    TYA
    SEC
    SBC #$11
    TAX
    LDA.l $00F0A4,x                 ; IntBlk_ActivationSides: hit from below ($08) but not from above ($04)
    AND #$0C                        ; (bank_00.asm:12749-12754; InteractionSideMask :12763-12764)
    CMP #$08
    BNE .held
    TXA
    JSR HitBlock
.held
    INC !pd_held
.none
    RTS
.turn
    LDA #$21                        ; as a big Mario's spin jump breaks it from above (CODE_00EE57,
    LDY #$03                        ; bank_00.asm:12450-12468): block $21 from side 3 -> CODE_028752's break
    JSL $00F17F                     ; HandleFunctionalBlockByID (bank_02.asm:902-922: score, ShatterBlock, air)
    INC !pd_breaks
    INC !pd_drill
    LDA.b #!pd_break_stop+1
    JMP Hitstop

; the functional block A (its offset, tile - $111) at the touch position, hit as a head-bump hits it: side 0 (from
; below), so it bumps up under him and gives what it gives. Not side 3: a block bounced from above pins Mario and
; launches him like a note block when its bounce ends ($7D = $A0 and the spring sound: BounceBlockSpr,
; bank_02.asm:2205-2251), which is not a landing.
HitBlock:
    LDY #$00
    JSL $00F17F                     ; HandleFunctionalBlockByID (bank_00.asm:12839), keeps X
    INC !pd_hits
    RTS

; In: A 8-bit, X = the stomped sprite (sprite code, SA-1). Reached by JML from $01A928, in CODE_01A924 (vanilla's
; spin-jump and Yoshi stomp kill, bank_01.asm:5548-5563; DisplayContactGfx already ran). In the drop (state 7, the
; hang over) and on its impact frame (8): no $7D = $F8 and no BoostMarioSpeed (:5550-5556), back at $01A935
; (JSR CODE_019ACB: status 4, the puff; then the spin-jump stars, the stomp combo, the spin-kill sound), and the game
; holds for the crush. Otherwise the replaced `LDA #$F8 : STA $7D`.
PoundStomp:
    LDA !pd_state
    CMP.b #!pds_impact
    BEQ .crush
    CMP.b #!pds_hang
    BNE .vanilla
    LDA !pd_timer
    BEQ .crush
.vanilla
    LDA #$F8
    STA $7D
    JML $01A92C
.crush
    INC !pd_kills
    LDA.b #!pd_crush_stop+1
    JSR Hitstop
    JML $01A935

; the game holds A - 1 frames from the next one (the eggs' hitstop: uberasm/gamemode/eggs.asm main: counts !eg_hitstop
; down and holds $9D and $13FB on every frozen frame, design/eggs.md "Hitstop"), unless something else holds it. Not
; from this frame on, as an egg's kill does: the rest of this sprite loop still runs, so a stack under the drop dies
; together, then the hold (design/pound.md "Enemies").
Hitstop:
    PHA
    LDA $9D
    ORA $13FB|!addr
    ORA $71
    ORA $1493|!addr
    BNE .no
    PLA
    CMP !eg_hitstop                 ; a longer hold already armed stays
    BCC +
    STA !eg_hitstop
+   RTS
.no
    PLA
    RTS

; the impact frame: state 8 for this frame. Vanilla's kapow (the cape's ground pound, bank_00.asm:12627-12632) on
; $1DFC, or the same kapow on $1DF9 when a block under his feet queued its own sound there this frame (a coin, an item,
; a crunch: Land runs first); an 8-frame ground shake (ScreenShakeTimer, CODE_00A2A9 bank_00.asm:4513-4528); vanilla's
; contact star at his feet (7 frames); Yoshi's squat (YoshiDuckTimer: his duck frame, Mario 4 px lower, as when Mario mounts him:
; bank_01.asm:14421-14435); a 3-frame hold from the next frame; the two "Yoshi stomp" dust clouds
Impact:
    LDA.b #!pds_impact
    STA !pd_state
    STZ !pd_timer
    INC !pd_impacts
    LDA $1DFC|!addr
    BNE .thud
    LDA.b #!pd_sfx_impact
    STA $1DFC|!addr
    BRA .shake
.thud
    LDA $1DF9|!addr                 ; both ports taken: the blocks' sounds and the other one stay
    BNE .shake
    LDA.b #!pd_sfx_thud
    STA $1DF9|!addr
.shake
    LDA $1887|!addr                 ; a longer shake already running stays
    CMP.b #!pd_shake
    BCS +
    LDA.b #!pd_shake
    STA $1887|!addr
+   LDA.b #!pd_squat
    STA $18AF|!addr
    JSR Star
    LDA.b #!pd_impact_stop+1
    JSR Hitstop
    LDX #$00
    JSR Dust
    LDX #$01
; one "Yoshi stomp" dust cloud (extended sprite $0F) sliding out from his feet, X = 0 right, 1 left: Mario + (8 / -8,
; $28), X speed $18 / $E8, $15 frames, in the first free of slots 7-0, as CODE_029C00 spawns them (bank_02.asm:
; 3673-3696; tables DATA_029BDE-DATA_029BE2, :3647-3654); none free: none
Dust:
    LDY #$07
-   LDA $170B|!addr,y               ; ExtSpriteNumber
    BEQ .found
    DEY
    BPL -
    RTS
.found
    LDA #$0F
    STA $170B|!addr,y
    LDA $96                         ; ExtSpriteYPosLow/High: PlayerYPosNext + $28
    CLC
    ADC #$28
    STA $1715|!addr,y
    LDA $97
    ADC #$00
    STA $1729|!addr,y
    LDA $94                         ; ExtSpriteXPosLow/High: PlayerXPosNext + 8 or - 8
    CLC
    ADC.l DustDX,x
    STA $171F|!addr,y
    LDA $95
    ADC.l DustDXHi,x
    STA $1733|!addr,y
    LDA.l DustSpeed,x               ; ExtSpriteXSpeed
    STA $1747|!addr,y
    LDA #$15                        ; ExtSpriteMisc176F: its frames
    STA $176F|!addr,y
    RTS

; the impact's flash: vanilla's contact star (smoke sprite 2, as DisplayContactGfx spawns a stomp's: bank_01.asm:
; 5888-5916) for 4 frames (its timer stands still while the game holds: bank_02.asm:3079-3084, so 7 in all) at Mario +
; (0, $1E), where a stomp on Yoshi puts it: his feet, just over the dust clouds (drawn in front of it); in the first
; free of the 4 smoke slots, else slot 0 (as vanilla). Smoke positions are low bytes, drawn against the camera.
Star:
    LDY #$03
-   LDA $17C0|!addr,y               ; SmokeSpriteNumber
    BEQ +
    DEY
    BPL -
    INY
+   LDA #$02
    STA $17C0|!addr,y
    LDA $94                         ; SmokeSpriteXPos: PlayerXPosNext
    STA $17C8|!addr,y
    LDA $96                         ; SmokeSpriteYPos: PlayerYPosNext + $1E
    CLC
    ADC #$1E
    STA $17C4|!addr,y
    LDA.b #!pd_star_frames
    STA $17CC|!addr,y               ; SmokeSpriteTimer
    RTS

DustDX:
    db $08,$F8
DustDXHi:
    db $00,$FF
DustSpeed:
    db $18,$E8

; the drop's sparkle trail: vanilla's star sparkle (minor extended sprite $05, the thrown egg's trail: design/eggs.md
; "Trail") every 2nd drop frame at Yoshi + one of 8 offsets in turn (Yoshi's Island's $0AEAB2 spread, handoff "Sparkle
; trail"), shrinking to a dot over 20 frames; only into a free slot (it never takes a busy one)
Sparkle:
    INC !pd_spark
    LDA !pd_spark
    AND #$01
    BNE .done
    LDY #$0B
-   LDA $17F0|!addr,y               ; minor extended sprites: 12 slots (PIXI asm/sa1def.asm:249-258)
    BEQ .found
    DEY
    BPL -
.done
    RTS
.found
    LDA #$05
    STA $17F0|!addr,y
    LDA !pd_spark_i
    INC A
    AND #$07
    STA !pd_spark_i
    TAX
    LDA $94                         ; X: Mario + 4 + dx (the 8x8 sparkle over Yoshi's middle)
    CLC
    ADC.l SparkDX,x
    STA $1808|!addr,y
    LDA $95
    ADC.l SparkDXHi,x
    STA $18EA|!addr,y
    LDA $96                         ; Y: Mario + dy (Yoshi's body, 14-36 px below Mario's top)
    CLC
    ADC.l SparkDY,x
    STA $17FC|!addr,y
    LDA $97
    ADC #$00
    STA $1814|!addr,y
    LDA #$00
    STA $182C|!addr,y               ; still: it stays where Yoshi was
    STA $1820|!addr,y
    LDA.b #!pd_spark_frames
    STA $1850|!addr,y
    RTS

SparkDX:                            ; YI's (-8, 24) (-4, 28) (0, 8) (4, 20) (8, 6) (2, 6) (-2, 26) (2, 14), + 4 / + 8
    db $FC,$00,$04,$08,$0C,$06,$02,$06
SparkDXHi:
    db $FF,$00,$00,$00,$00,$00,$00,$00
SparkDY:
    db $20,$24,$10,$1C,$0E,$0E,$22,$16

; In: A 16-bit = the delta (Mario's screen Y - $7C, 0 or more), X and Y 8-bit, Y = 2, DB = $00, D = $3000. Reached by
; JSL from $00F823, CODE_00F7F4's scroll-down path in UpdateScreenPosition (GM14 runs it before the player code:
; CODE_00A28A, bank_00.asm:4490-4497). Vanilla then moves the camera down by the delta but at most 5 px a frame
; (CODE_00F883, :13858-13877), the drop moves 7.94: in a pound (states 7-12) this moves it up to 3 px first, so it goes
; down up to 8 and Mario stays on its line (design/pound.md "Camera"). Vanilla's clamp to the level's bottom runs after.
; Out: A = the delta, X = 0 and ScreenScrollAtWill = 0 (the replaced `LDX #$00 : STX ScreenScrollAtWill`), Y = 2.
PoundCam:
    LDX !pd_state
    CPX.b #!pds_hang
    BCC .done
    CMP.w #!pd_cam_vanilla+1
    BCC .done
    SEC
    SBC.w #!pd_cam_vanilla
    CMP.w #!pd_cam_speed-!pd_cam_vanilla+1
    BCC +
    LDA.w #!pd_cam_speed-!pd_cam_vanilla
+   CLC
    ADC $1C                         ; Layer1YPos
    STA $1C
    LDA $02                         ; the delta again for CODE_00F883
.done
    LDX #$00
    STX $1404|!addr                 ; ScreenScrollAtWill
    RTL

; a pound ends: A = how (!pde_*); Down still held latches the count, so a held Down never starts another at once
End:
    STA !pd_ends
    STZ !pd_state
    STZ !pd_timer
    STZ !pd_buffer
    LDA $15
    AND #$04
    BEQ +
    LDA.b #!pd_latched
+   STA !pd_count
    RTS

; In: A, X, Y 8-bit; DB = $00; D = $3000; on the SA-1 (SA-1 Pack runs DrawMarioAndYoshi there). Reached by JML from
; $00E458, the end of DrawMarioAndYoshi, on every frame Mario is drawn (frozen frames too: bank_00.asm:4531), after
; Mario's tiles (OAM $0310/$0314: DATA_00E2B2 :11267, CODE_00E45D :11482-11533) and Yoshi's (CODE_01EA70 -> CODE_01EF18,
; bank_01.asm:14336-14353, :14933-14998). First the replaced JSR CODE_00F636 (Mario's dynamic tiles, from the block
; bytes in $09-$0C, so before this code uses them) through the RTL at $0084CF; then the flip's step or the drawn frame
; for this frame (!pd_step, which uberasm/gamemode/pound.asm end: shows and clears; design/pound.md "The flip", "The
; drop pose and the squash"): by the state this draw shows, the one before this frame's physics; then PLB : RTL.
PoundDraw:
    PHK
    PEA.w .ret-1
    PEA.w $84CF-1
    JML $00F636
.ret
    LDA !pd_state
    BEQ .done
    CMP.b #!pds_free
    BCS .done
    TAX
    LDA.l StepOf,x
    STA !pd_step
    CMP.b #!pdf_drop
    BCS .done                       ; a drawn frame: end: points his tiles at it, nothing moves
    JSR Turn
.done
    PLB
    RTL

StepOf:                             ; states 1-5: tuck, quarter, half, three quarters, tuck; 6-7 the drop pose; 8-11
    db !pdf_none,!pdf_tuck,!pdf_quarter,!pdf_half,!pdf_three,!pdf_tuck      ; the squash (the state this draw shows:
    db !pdf_drop,!pdf_drop,!pdf_squash,!pdf_squash,!pdf_squash,!pdf_squash  ; the draw runs before the physics)

; the 4 blocks of the pair: Mario's top and bottom at OAM $10/$14 (+$300), Yoshi's head and body at his !15EA - 4 and
; !15EA (CODE_01EF18 leaves !15EA on the body; no turn and no pipe in a pound, so the head is the entry before it).
; Only if they hold Mario's ($00, $02) and Yoshi's ($06, $08) dynamic tiles; otherwise no step this frame. The turned
; steps move each block's centre about the middle of the 4 blocks' box: forward is Yoshi's facing (clockwise facing
; right); the half and three-quarter steps also flip each block both ways (the quarter-turned pixels are stored
; counter-clockwise, so the facing's X flip turns them clockwise).
Turn:
    LDX $18E2|!addr                 ; YoshiIsLoose: his slot + 1 (CODE_01EA70 draws that slot)
    BEQ .no
    DEX
    LDA !spr_157c,x
    STA $04                         ; 0 = facing right
    LDA !spr_15ea,x
    STA $03                         ; his body
    SEC
    SBC #$04
    STA $02                         ; his head
    LDA #$10
    STA $00                         ; Mario's top
    LDA #$14
    STA $01                         ; Mario's bottom
    LDX #$03
-   LDY $00,x
    LDA $6302,y                     ; OAM tile (the $0300 table, BW-RAM on SA-1)
    CMP.l TurnTiles,x
    BNE .no
    DEX
    BPL -
    LDA !pd_step
    CMP.b #!pdf_quarter
    BCS .turn
    RTS                             ; the tuck: they stay
.no
    STZ !pd_step
    RTS
.turn
    LDX #$03                        ; their screen positions, signed: X 9-bit (the size table's bit 0), Y < $E0 or above
-   LDY $00,x
    TYA
    LSR
    LSR
    TAY
    LDA $6460,y                     ; size table: bit 0 = X bit 8
    AND #$01
    XBA
    LDY $00,x
    LDA $6300,y
    REP #$20
    CMP.w #$0100
    BCC +
    ORA.w #$FE00
+   PHA
    TXA
    ASL
    TAY
    PLA
    STA !pd_ox,y
    SEP #$20
    LDY $00,x
    LDA $6301,y
    REP #$20
    AND.w #$00FF
    CMP.w #$00E0
    BCC +
    ORA.w #$FF00
+   PHA
    TXA
    ASL
    TAY
    PLA
    STA !pd_oy,y
    SEP #$20
    DEX
    BPL -
    REP #$20                        ; the box's middle: ((min + max + 16) / 2)
    LDA !pd_ox
    STA $06
    STA $08
    LDA !pd_oy
    STA $0A
    STA $0C
    LDY #$06
-   LDA !pd_ox,y
    CMP $06
    BPL +
    STA $06
+   CMP $08
    BMI +
    STA $08
+   LDA !pd_oy,y
    CMP $0A
    BPL +
    STA $0A
+   CMP $0C
    BMI +
    STA $0C
+   DEY
    DEY
    BPL -
    LDA $06
    CLC
    ADC $08
    CLC
    ADC.w #$0010
    CMP.w #$8000
    ROR
    STA !pd_px
    LDA $0A
    CLC
    ADC $0C
    CLC
    ADC.w #$0010
    CMP.w #$8000
    ROR
    STA !pd_py
    SEP #$20
    LDA !pd_step                    ; which turn: 0 quarter clockwise, 1 half, 2 three quarters clockwise (facing
    SEC                             ; left: the other way round, so quarter and three swap)
    SBC.b #!pdf_quarter
    CMP #$01
    BEQ +
    LDY $04
    BEQ +
    EOR #$02
+   STA $05
    LDX #$03
.block
    TXA
    ASL
    TAY
    REP #$20
    LDA !pd_ox,y                    ; $06 = dx, $08 = dy of the block's centre from the middle
    CLC
    ADC.w #$0008
    SEC
    SBC !pd_px
    STA $06
    LDA !pd_oy,y
    CLC
    ADC.w #$0008
    SEC
    SBC !pd_py
    STA $08
    LDA $05
    AND.w #$00FF
    BEQ .q
    CMP.w #$0001
    BEQ .h
    LDA $08                         ; three quarters clockwise: (dx, dy) -> (dy, -dx)
    STA $0A
    LDA $06
    EOR.w #$FFFF
    INC A
    STA $0C
    BRA .put
.q  LDA $08                         ; a quarter clockwise: (dx, dy) -> (-dy, dx)
    EOR.w #$FFFF
    INC A
    STA $0A
    LDA $06
    STA $0C
    BRA .put
.h  LDA $06                         ; half: (-dx, -dy)
    EOR.w #$FFFF
    INC A
    STA $0A
    LDA $08
    EOR.w #$FFFF
    INC A
    STA $0C
.put
    LDA !pd_px                      ; the new top-left
    CLC
    ADC $0A
    SEC
    SBC.w #$0008
    STA $0A
    LDA !pd_py
    CLC
    ADC $0C
    SEC
    SBC.w #$0008
    STA $0C
    SEP #$20
    LDY $00,x
    LDA $0A
    STA $6300,y                     ; X, low 8 bits
    LDA $0C
    STA $6301,y                     ; Y
    LDA !pd_step
    CMP.b #!pdf_quarter
    BEQ +
    LDA $6303,y                     ; half and three quarters: both flips
    EOR #$C0
    STA $6303,y
+   TYA
    LSR
    LSR
    TAY
    LDA $6460,y                     ; X bit 8
    AND #$FE
    STA $0E
    LDA $0B
    AND #$01
    ORA $0E
    STA $6460,y
    DEX
    BMI +
    JMP .block
+   RTS

TurnTiles:                          ; Mario's top, bottom; Yoshi's head, body: their dynamic OBJ tiles
    db $00,$02,$06,$08

; In: A 8-bit. JSL'd by FlutterBounce (BoostMarioSpeed, every bounce off a sprite): a bounce ends the pound (Yoshi's
; Island: bouncers cancel it, $03B20B). The crush takes the bounce out of vanilla's kill before it gets here.
PoundBounce:
    LDA !pd_state
    BEQ +
    LDA.b #!pde_bounce
    JSR End
+   RTL

assert pc() <= $B2FFFF, "the pound overflows bank $B2"
