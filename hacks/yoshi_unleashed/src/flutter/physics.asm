; =============================================================================
; CODE: the flutter physics (design/flutter.md "One frame of the flutter"; numbers: design/pillars.md "Rules")
; Address:  $B08008- (SNES, SA-1 sa1rom), after bank $B0's RATS tag (src/rats.asm)
; Does:     FlutterPhysics runs in place of CODE_00D7E4's first two instructions (src/hooks/flutter_physics.asm) on
;           the SA-1, inside the player code (SA1-Pack-140 boost/level_mode.asm:13-15). It is design/flutter_sim.py
;           `step` frame for frame: keep the two in step. FlutterBounce flags a stomp (src/hooks/flutter_bounce.asm).
;           The ground pound runs first (PoundPhysics, src/pound/pound.asm): while it holds the speeds, no flutter.
; Space:    FREESPACE.md row $B08000-$B0FFFF
; =============================================================================
incsrc "../../shared/flutter.asm"

!addr = $6000                       ; SA-1: $0100-$1FFF lives at $6100-$7FFF (packs/smw/RAM.md "SA-1 column")

org $B08008

; In: A, X, Y 8-bit; DB = $00 (vanilla operands like $7407 need it); D = $3000. Reached by JML from $00D7E4,
; inside a JSR from bank 00 (CODE_00CD82 bank_00.asm:8949, YoshiWingsAni :8299, :8285), so every exit is a JML
; into bank 00: the vanilla start ($00D7E9 / $00D824), gravity only ($00D928) or an RTS ($00D7A4).
FlutterPhysics:
    JSL PoundPhysics                ; the ground pound comes first (src/pound/pound.asm, design/pound.md): carry set =
    BCC +                           ; it set this frame's speeds, so no flutter and no vanilla gravity
    JML $00D7A4
+   LDA $187A|!addr                 ; riding Yoshi
    BEQ .off
    LDA $71                         ; normal player state ($71 = 0), not cape flying
    ORA $1407|!addr
    BNE .off
    LDA $141E|!addr                 ; Yoshi with wings: vanilla wing physics (bank_00.asm:10393-10397)
    CMP #$02
    BCS .off
    LDA $72
    BEQ .ground
    CMP #$0C                        ; caped P-speed takeoff rise: $72 = $0C, $149F > 1 (bank_00.asm:10408-10414)
    BNE .air
    LDA $19
    CMP #$02
    BNE .air
    LDA $149F|!addr
    CMP #$02
    BCC .air
.off
    LDA #$01
    STA !fl_st
    STZ !fl_cd
    STZ !fl_bounce
    BRA .vanilla
.ground                             ; landed: armed for the next airtime
    LDA #$01
    STA !fl_st
    STZ !fl_cd
    STZ !fl_used
    STZ !fl_ext
    STZ !fl_rel
    STZ !fl_bounce
.vanilla                            ; the two replaced instructions, then vanilla's own path
    LDY $1407|!addr
    BNE +
    JML $00D7E9
+   JML $00D824

.air
    LDA !fl_bounce                  ; a stomp since the last frame: re-armed, the next flutter is extended
    BEQ .no_bounce
    STZ !fl_bounce
    LDA #$01
    STA !fl_st
    STA !fl_ext
    STZ !fl_cd
    STZ !fl_used
    STZ !fl_rel
    STZ !fl_perfect
    BRA .tick
.no_bounce
    LDA !fl_st                      ; kicking, but $7D is not what the kick wrote: a ceiling (bank_00.asm:8897-8903,
    CMP #$02                        ; :12292-12295) or another push ended it; 20 frames after a ceiling
    BNE .tick
    LDA $7D
    CMP !fl_last_v
    BEQ .tick
    LDA #$01
    STA !fl_st
    STZ !fl_ext
    STZ !fl_perfect
    LDA $77
    AND #$08
    BEQ +
    LDA.b #!fl_ceiling_cd
+   STA !fl_cd

.tick
    LDA !fl_cd
    BEQ +
    DEC !fl_cd
+   LDA $15                         ; B (or A) held: $15 bit 7 (bank_00.asm:821-824)
    BMI +
    LDA #$01
    STA !fl_rel
+   LDA !fl_st                      ; used: a fresh B press re-arms once the cooldown is below 8
    BNE .start
    BIT $16                         ; B newly pressed: $16 bit 7 (bank_00.asm:827-830)
    BPL .start
    LDA !fl_cd
    CMP.b #!fl_repress
    BCS .start
    LDA #$01
    STA !fl_st

.start                              ; armed, cooldown over, B held: maybe start
    LDA !fl_st
    CMP #$01
    BNE .kick
    LDA !fl_cd
    BNE .kick
    LDA $15
    BPL .kick
    LDA !fl_used                    ; Perfect Flutter: the first of the airtime, B released since takeoff, a fresh
    BNE .hover                      ; press while |$7D| <= 12: the speed is zeroed and the lift starts at once
    LDA !fl_rel
    BEQ .hover
    BIT $16
    BPL .hover
    LDA $7D
    CLC
    ADC.b #!fl_pf_window
    CMP.b #(!fl_pf_window*2)+1
    BCS .hover
    REP #$20
    STZ !fl_v256
    SEP #$20
    LDA #$01
    STA !fl_perfect
    BRA .go
.hover                              ; held B: falling faster than 22
    LDA $7D
    BMI .kick
    CMP.b #!fl_trigger
    BCC .kick
    REP #$20
    AND.w #$00FF
    ASL #4
    STA !fl_v256
    SEP #$20
    STZ !fl_perfect
.go
    LDA #$02
    STA !fl_st
    LDA #$01
    STA !fl_used
    INC !fl_count

.kick
    LDA !fl_st
    CMP #$02
    BEQ .kicking
.wait                               ; a caped rider, armed, B held: no float yet, so the kick can start
    LDA $19
    CMP #$02
    BNE +
    LDA !fl_st
    CMP #$01
    BNE +
    LDA $15
    BPL +
    JML $00D928                     ; CODE_00D928: gravity only, $72 $0B -> $24 (bank_00.asm:10439-10459)
+   JMP .vanilla

.kicking
    LDA $15                         ; B released: the flutter ends
    BPL .stop
    REP #$20                        ; rising at the end speed (extended: -704, else -384): it ends
    LDA !fl_v256
    LDX !fl_ext
    BNE .ext_end
    SEC
    SBC.w #!fl_end
    BRA .end_cmp
.ext_end
    SEC
    SBC.w #!fl_ext_end
.end_cmp
    BEQ .stop16
    BMI .stop16
    LDA !fl_v256                    ; a = -16 - max(0, v256 - 272) >> 3
    SEC
    SBC.w #!fl_knee
    BPL +
    LDA.w #$0000
+   LSR #3
    STA $00
    LDA !fl_v256
    SEC
    SBC.w #!fl_lift
    SEC
    SBC $00
    STA !fl_v256
    CMP.w #$8000                    ; $7D = v256 >> 4 (arithmetic)
    ROR
    CMP.w #$8000
    ROR
    CMP.w #$8000
    ROR
    CMP.w #$8000
    ROR
    SEP #$20
    STA $7D
    STA !fl_last_v
    JML $00D7A4                     ; Return00D7A4 (bank_00.asm:10162-10163): vanilla gravity skipped this frame

.stop16
    SEP #$20
.stop
    STZ !fl_st
    STZ !fl_ext
    STZ !fl_perfect
    LDA $19
    CMP #$02
    BEQ .cape_stop
    LDA.b #!fl_cooldown
    STA !fl_cd
    JMP .vanilla
.cape_stop                          ; the cape's rest; with B held the cape opens into the vanilla float at once
    LDA.b #!fl_cape_cooldown          ; ($14A5 = 16: CODE_00D8FF bank_00.asm:10418-10436)
    STA !fl_cd
    LDA $15
    BPL +
    LDA #$10
    STA $14A5|!addr
+   JMP .vanilla

; In: A 8-bit (sprite code). Reached by JML from BoostMarioSpeed ($01AA33, bank_01.asm:5694-5703), every stomp
; while riding (bank_01.asm:5507-5513, :5544-5554). Redoes `LDA $74 : BNE Return01AA41`. A bounce also ends a
; ground pound (PoundBounce, src/pound/pound.asm).
FlutterBounce:
    LDA $74
    BNE .climbing
    LDA #$01
    STA !fl_bounce
    JSL PoundBounce
    JML $01AA37
.climbing
    JML $01AA41

assert pc() <= $B0FFFF, "flutter physics overflow bank $B0"
