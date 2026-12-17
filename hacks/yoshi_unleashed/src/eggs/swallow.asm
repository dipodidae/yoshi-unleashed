; =============================================================================
; CODE: a swallowed enemy lays an egg (design/eggs.md "Where eggs come from"; pillar 6)
; Address:  $B18008- (SNES, SA-1 sa1rom), after bank $B1's RATS tag (src/rats.asm)
;           through (src/hooks/egg_swallow.asm), inside Yoshi's sprite code on the SA-1. Unless a berry was eaten or
;           the sprite is a non-enemy, it spawns the egg sprite (pixi/sprites/egg.asm, state NEW) at Yoshi.
;           SpawnEggL (at the fixed !eg_spawn_long, shared/eggs.asm) is the same spawn for
;           uberasm/gamemode/eggs.asm, which brings carried eggs back into a new room (design/eggs.md "Carried eggs").
;           EggMouth (src/hooks/egg_mouth.asm): a Koopa or a shell the tongue brings back is swallowed at once.
;           EggBerry (src/hooks/egg_berry.asm): vanilla's berry reward pops out of Yoshi, without its egg.
; Space:    FREESPACE.md row $B18000-$B1FFFF
; =============================================================================
incsrc "../../shared/eggs.asm"

!addr = $6000                       ; SA-1: $0100-$1FFF lives at $6100-$7FFF (packs/smw/RAM.md "SA-1 column")

; SA-1 sprite tables (UberASMTool21/asm/base/uber_defines.asm:221-229, :155-159; PIXI asm/sa1def.asm:173-191)
!spr_num    = $3200                 ; !9E
!spr_y_lo   = $3216                 ; !D8
!spr_x_lo   = $322C                 ; !E4
!spr_status = $3242                 ; !14C8
!spr_y_hi   = $3258                 ; !14D4
!spr_x_hi   = $326E                 ; !14E0
!spr_extra  = $6040                 ; !7FAB10, PIXI extra bits ($08 = custom)
!spr_state  = $30D8                 ; !C2 (DP $D8 on SA-1): the egg's state
!spr_pos    = $3360                 ; !1594: line position
!spr_delay  = $3284                 ; !151C: delay in trail samples
!spr_colour = $329A                 ; !1528: colour
!spr_custom = $6083                 ; !7FAB9E, PIXI custom sprite number
!spr_1686   = $762C                 ; $1686 (SpriteTweakerE): bit 1 = stays in Yoshi's mouth (SA-1 Pack remap)
!spr_157c   = $3334                 ; $157C: facing, 0 right (packs/smw/RAM.md spr_157c)
!spr_xspd   = $30B6                 ; !B6 (DP $B6 on SA-1): X speed
!spr_yspd   = $309E                 ; !AA (DP $9E on SA-1): Y speed
!spr_slots  = 22                    ; SA-1 Pack More Sprites (packs/smw/RAM.md "Sprite tables")

org $B18008
    assert pc() == !eg_spawn_long, "shared/eggs.asm !eg_spawn_long must name this address"
    JML SpawnEggL                   ; uberasm/gamemode/eggs.asm calls this fixed address

; In: A, X, Y 8-bit; X = Yoshi's slot; Y = the eaten sprite's slot (its status is already 0, its number intact:
; bank_01.asm:15263-15278, :15500-15569) or, for a berry, anything (EatenBerryType != 0, :15070). Reached by JML
; from $01F0D3; returns to $01F0D8 (JSL CODE_05B34A, the vanilla coin) with X and Y kept.
EggSwallow:
    LDA #$06                        ; the replaced `LDA #!SFX_GULP : STA SPCIO0` (bank_01.asm:15160-15161)
    STA $1DF9|!addr
    LDA $18D6|!addr                 ; EatenBerryType: a berry lays no egg
    BNE .done
    PHX
    PHY
    LDA !spr_num,y
    LDX.b #NoEggEnd-NoEgg-1
-   CMP.l NoEgg,x
    BEQ .no_egg
    DEX
    BPL -
    PLY
    PLX
    REP #$20                        ; a NEW egg (it joins the line on its first frame), green; $0D-$0F kept
    LDA $0D
    PHA
    LDA $0E
    PHA
    SEP #$20
    LDA.b #!egs_new
    STA $0D
    STZ $0E
    STZ $0F
    LDA #$01                        ; status 1: PIXI's init frame first
    JSR SpawnEgg
    REP #$20
    PLA
    STA $0E
    PLA
    STA $0D
    SEP #$20
    BRA .done
.no_egg
    PLY
    PLX
.done
    JML $01F0D8

NoEgg:                              ; non-enemies that reach the gulp (design/eggs.md): springboard, POW, directional
    db $2F,$3E,$45,$53,$7E,$7F,$80  ; coins, throw block, red coin, flying 1-up, key
NoEggEnd:

; One egg rule (design/eggs.md "Where eggs come from", E-13). In: A, X, Y 8-bit; X = Yoshi's slot, Y = the sprite his
; tongue brings back (CODE_01F344, bank_01.asm:15477-15498). Reached by JML from $01F34F. Vanilla keeps a sprite whose
; $1686 has bit 1 in his mouth ($01F356: 1020 frames before the gulp); a vanilla Koopa, Parakoopa or shell ($04-$0C)
; goes to the instant eat ($01F373) instead, whose gulp lays its egg. Custom sprites and everything else: vanilla.
EggMouth:
    LDA !spr_extra,y
    AND #$08
    BNE .vanilla
    LDA !spr_num,y
    CMP #$04
    BCC .vanilla
    CMP #$0D
    BCS .vanilla
    JML $01F373
.vanilla
    LDA !spr_1686,y
    AND #$02
    BEQ +
    JML $01F356
+   JML $01F373

; Fruit never shows an egg (design/eggs.md "Where eggs come from", E-13). In: A = vanilla's berry reward ($74 a
; mushroom for the 10th red berry, $6A the coin-game cloud for the 2nd pink one), X = Yoshi's slot (CODE_01F0D3 runs in
; his code), 8-bit. Reached by JML from $01F125 instead of the 32-frame egg lay (EggLaidTimer, CODE_01EC78): the reward
; pops out of his mouth at once, as the egg's hatch would leave it (number, InitSpriteTables, status 8: CODE_01F83D,
; bank_01.asm:16158-16181), up and forward, with a puff of smoke and vanilla's spit sound. Returns to the RTS at $01F12D.
; Keeps X; no free slot: no reward (as vanilla's lay, :14624-14627). A JML keeps the caller's data bank ($01: Yoshi's
; code, SA1-Pack-140/boost/sprites.asm:517-520), so this sets its own for BerryDX/BerryXSpeed and gives $01 back.
EggBerry:
    PHB
    PHK
    PLB
    PHA
    LDA $0E
    PHA
    LDA $0F
    PHA
    JSL $02A9E4                     ; FindFreeSprSlot: Y = a free slot, A = Y (minus: none); uses $0E/$0F
    BMI .out
    LDA $03,s
    STA !spr_num,y
    STX $0F                         ; Yoshi's slot
    TYX
    JSL $07F7D2                     ; InitSpriteTables (bank_07.asm), X = the reward
    LDA #$08
    STA !spr_status,x
    LDY $0F                         ; Y = Yoshi
    LDA !spr_157c,y                 ; his facing (0 right): the reward goes his way
    STA !spr_157c,x
    PHY
    TAY
    LDA BerryXSpeed,y
    STA !spr_xspd,x
    LDA BerryDX,y
    STA $0E
    PLY
    LDA.b #!eg_berry_yspeed
    STA !spr_yspd,x
    LDA !spr_x_lo,y                 ; at his mouth: his X +- 16, his Y
    CLC
    ADC $0E
    STA !spr_x_lo,x
    LDA $0E
    BMI +
    LDA !spr_x_hi,y
    ADC #$00
    BRA ++
+   LDA !spr_x_hi,y
    ADC #$FF
++  STA !spr_x_hi,x
    LDA !spr_y_lo,y
    STA !spr_y_lo,x
    LDA !spr_y_hi,y
    STA !spr_y_hi,x
    TXY                             ; Y = the reward, X = Yoshi again
    LDX $0F
    JSR BerryPuff
    LDA.b #!eg_sfx_spit
    STA $1DF9|!addr
.out
    PLA
    STA $0F
    PLA
    STA $0E
    PLA
    PLB
    JML $01F12D

BerryDX:                            ; from Yoshi to his mouth, facing right / left
    db 16, -16
BerryXSpeed:
    db $10, $F0

; a puff of smoke (smoke sprite 1, $1B frames, as CODE_028A44: bank_02.asm:1298-1317) where the reward pops out: the
; first free of the 4 smoke slots ($17C0 number, $17C4 Y, $17C8 X, $17CC timer: rammap.asm:1801-1804, low bytes, drawn
; against the camera), none free: none. In: Y = the reward. Keeps X, Y.
BerryPuff:
    PHX
    LDX #$03
-   LDA $17C0|!addr,x
    BEQ .found
    DEX
    BPL -
    PLX
    RTS
.found
    LDA #$01
    STA $17C0|!addr,x
    LDA !spr_x_lo,y
    STA $17C8|!addr,x
    LDA !spr_y_lo,y
    STA $17C4|!addr,x
    LDA #$1B
    STA $17CC|!addr,x
    PLX
    RTS

; In: A, X, Y 8-bit; X = Yoshi's slot; $0D = state, $0E = line position, $0F = colour (pixi/sprites/egg.asm).
; A respawned line egg is spawned in status 8, so the line count check (eggs.asm Scan) sees it at once; its delay
; starts at 1. Out: carry clear if spawned. Keeps X, Y and $00-$03, $0D-$0F.
SpawnEggL:
    PHB
    PHK
    PLB
    LDA #$08
    JSR SpawnEgg
    PLB
    RTL

; The egg sprite at Yoshi's body row, as PIXI's spawn does it (pixi_v1.43/routines/Spawn/Sprite.asm):
; number, InitSpriteTables ($07F7D2), custom number, PIXI's SetSpriteTables (the $0187A7 hijack, pixi asm/main.asm:162-163,
; :1016-1080, it uses $00-$02), extra bits $08, then its state from $0D-$0F and the status in A (1 = init first).
; No free slot: no egg (carry set). Keeps X, Y and $00-$03.
SpawnEgg:
    PHX
    PHY
    PHA
    REP #$20
    LDA $00
    PHA
    LDA $02
    PHA
    SEP #$20
    LDY.b #!spr_slots-1
-   LDA !spr_status,y
    BEQ .free
    DEY
    BPL -
    SEC
    BRA .out
.free
    TXA                             ; $00 = Yoshi's slot
    STA $00
    TYX
    LDA.b #!egg_sprite
    STA !spr_num,x
    JSL $07F7D2                     ; InitSpriteTables (bank_07.asm)
    LDA.b #!egg_sprite
    STA !spr_custom,x
    LDA $00
    PHA
    JSL $0187A7                     ; PIXI: custom tweakers from the egg's cfg
    PLY                             ; Y = Yoshi's slot
    LDA #$08
    STA !spr_extra,x
    LDA !spr_x_lo,y
    STA !spr_x_lo,x
    LDA !spr_x_hi,y
    STA !spr_x_hi,x
    LDA !spr_y_lo,y
    CLC
    ADC.b #!eg_body_dy
    STA !spr_y_lo,x
    LDA !spr_y_hi,y
    ADC #$00
    STA !spr_y_hi,x
    LDA $0D
    STA !spr_state,x
    LDA $0E
    STA !spr_pos,x
    LDA $0F
    STA !spr_colour,x
    LDA.b #!eg_new_delay
    STA !spr_delay,x
    LDA $05,s                       ; the status the caller asked for (pushed after X and Y)
    STA !spr_status,x
    LDA $0D
    BNE +
    INC !eg_made                    ; a new egg (not a respawn)
+   CLC
.out
    REP #$20
    PLA
    STA $02
    PLA
    STA $00
    SEP #$20
    PLA
    PLY
    PLX
    RTS

assert pc() <= $B1FFFF, "egg code overflow bank $B1"
