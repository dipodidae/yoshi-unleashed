; =============================================================================
; Yoshi Unleashed: egg state and numbers, shared by src/ (asar), pixi/ and uberasm/
; ./rf build copies shared/ into every tool's scratch folder (packs/smw/README.md): PIXI and UberASM files include
; "../shared/eggs.asm", src/ includes it by its relative path (CORE-007).
; Spec: design/eggs.md. Rules and numbers: design/pillars.md "Egg rules". RAM rows + citations: RAM.md.
; =============================================================================
if not(defined("egg_defs"))
!egg_defs = 1

; --- The egg's PIXI sprite number (pixi/list.txt)
!egg_sprite         = $00

; --- Globals: I-RAM $3620-$363F (after the flutter's $3600-$360D). Both CPUs: the eggs run on the SA-1 with the
; sprites, uberasm/gamemode/eggs.asm on the S-CPU (SMW-062). Cleared on reset only; eggs.asm init: clears them on
; every level and room start.
!eg                 = $3620
!eg_count           = !eg+0     ; eggs in the line, 0-6
!eg_aim             = !eg+1     ; aim state (E-3), 0 idle
!eg_timer           = !eg+2     ; frames left in the aim state (E-3)
!eg_held            = !eg+3     ; slot + 1 of the held egg, 0 none (E-3)
!eg_press           = !eg+4     ; 1 = the egg button was pressed this frame (E-3)
!eg_trail_i         = !eg+5     ; the newest trail sample, 0-127
!eg_trail_acc       = !eg+6     ; horizontal travel since the last ground sample, 1/16 px
!eg_prev_x          = !eg+7     ; 2 bytes: Yoshi's X last frame
!eg_trail_ok        = !eg+9     ; 1 = the trail holds this room's samples
!eg_platform        = !eg+10    ; 1 = every target delay is 1 (Mario on a sprite platform), set by eggs.asm end:
!eg_made            = !eg+11    ; eggs laid since power-on, wraps (tests)
!eg_popped          = !eg+12    ; eggs pushed out of a full line since power-on, wraps (tests)
!eg_angle           = !eg+13    ; 2 bytes: the cursor's angle, Yoshi's Island units 0..$2E00 (-45 .. +84.4 deg)
!eg_aspeed          = !eg+15    ; 2 bytes: the sweep, +$C0 or -$C0 a frame
!eg_radius          = !eg+17    ; 2 bytes: grows $30 a frame while aiming (YI $7000E0)
!eg_cx              = !eg+19    ; 2 bytes: the cursor's centre, level X
!eg_cy              = !eg+21    ; 2 bytes: level Y
!eg_down_t          = !eg+23    ; frames Down has been held while aiming
!eg_buffer          = !eg+24    ; 1 = A was pressed during the wind-up: throw on the first aim frame
!eg_cancel          = !eg+25    ; 1 = eggs.asm main: saw a cancel (Y, Down+A) this frame
!eg_thrown          = !eg+26    ; eggs thrown since power-on, wraps (tests)
!eg_hits            = !eg+27    ; sprites killed by eggs since power-on, wraps (tests)
!eg_breaks          = !eg+28    ; eggs broken on a 4th surface since power-on, wraps (tests)
!eg_gfx_tile        = !eg+29    ; the egg's OBJ tile (page 1) in this room: set by uberasm/level/egg_gfx.asm init:
!eg_hitstop         = !eg+30    ; frames of a kill's freeze left ($9D + $13FB held), counted down by eggs.asm main:

; --- Carried eggs (design/eggs.md "Carried eggs"): I-RAM $3640-$3647, kept through level and room starts (init:
; does not clear them); eggs.asm end: mirrors the line here every frame, a room that starts with Yoshi carried
; spawns them again; a death or a room without Yoshi clears them; uberasm/gamemode/eggs_reset.asm (file select) too.
!eg_save_n          = $3640     ; eggs to bring along (the line + a held egg), 0-6
!eg_save_c          = $3641     ; 6 bytes: their colours, front first
!eg_respawn         = $3647     ; 1 = this room started with Yoshi carried: spawn the saved eggs when he shows up
!eg_cache_ok        = $3648     ; 1 = !eg_cache holds vanilla's egg and shell piece (I-RAM: cleared on reset only)
!eg_spawn_long      = $B18008   ; src/eggs/swallow.asm `JML SpawnEggL`: an egg sprite at Yoshi (eggs.asm calls it)

; --- WRAM $7E0E00-$7E0FFF (S-CPU only; SA-1 Pack W-RAM.html: $7E:0010-$0FFF "Empty. Not cleared."): egg art buffers
!eg_cache           = $7E0F00   ; 160 bytes: vanilla's egg (64 + 64) and shell piece (32), copied from VRAM in the
                                ; first GFX13 room for the switch rooms (uberasm/level/egg_gfx.asm)

; --- The trail: BW-RAM $418B00-$418D7F, 128 samples of Yoshi's position (design/eggs.md "The trail")
!eg_trail_n         = 128
!eg_trail_x         = $418B00   ; 128 words: Yoshi's sprite X
!eg_trail_y         = $418C00   ; 128 words: Yoshi's sprite Y + 16 (his body row)
!eg_trail_f         = $418D00   ; 128 bytes: bit 0 = written in the air, bit 1 = in a pipe animation

; --- Egg sprite tables (PIXI/UberASM sprite-table names; SA-1 addresses in their defines)
; !C2    state            !1594  line position 1-6 (0 = not in the line)
; !151C  delay, samples   !1528  colour: 0 green, 1 yellow, 2 red
; !1540  loose: frames left (the sprite engine counts it down, CODE_0180D2 bank_01.asm:143-166)
; !154C  loose: frames before Yoshi can take it back
; !1570  ricochets so far        !1FE2  thrown: frames before it can hit a block again
; !1602  held: the wind-up's X offset from the set, signed px; !160E its Y offset (pixi/sprites/egg.asm HeldPos)
; !1504  thrown: frames to the next trail sparkle (pixi/sprites/egg.asm Trail)
; !1558  laid: frames left of its hop out of Yoshi's back (the sprite engine counts it down; pixi/sprites/egg.asm Hop)
!egs_new            = 0         ; just laid: joins the line on its first frame
!egs_line           = 1
!egs_held           = 2         ; at Yoshi's mouth while he aims
!egs_thrown         = 3         ; flying: ricochets, hits
!egs_loose          = 4

; --- Aim states (!eg_aim; design/eggs.md "Aiming and throwing")
!ega_idle           = 0
!ega_windup         = 1
!ega_aim            = 2
!ega_throw          = 3
!ega_recover        = 4
!eg_windup_frames   = 5
!eg_throw_frames    = 4
!eg_recover_frames  = 12
!eg_cancel_down     = 8         ; frames of Down that cancel an aim
!eg_pose_head       = $8A40     ; the throw pose: Yoshi's open-mouth head (frame 6's, tile $2A), its top row's source
!eg_pose_tail       = 6         ; RECOVER frames that keep the pose

; --- Cursor and throw (Yoshi's Island bank0B.asm:15190-15367, design/eggs.md)
!eg_ang_start       = $0400
!eg_ang_top         = $2E00
!eg_ang_lift        = $2600
!eg_ang_step        = $00C0
!eg_rad_step        = $0030
!eg_rad_lift        = $0100     ; below this the cursor lifts (the first 6 frames)
!eg_rad_max         = $0280
!eg_dist_base       = $0030     ; 48 px
!eg_dist_max        = $0048     ; 72 px
!eg_speed           = $7F       ; 7.9 px a frame (YI $07F0 / 16)
; Hold and throw (design/eggs.md "Hold and throw"): the egg's top-left from Yoshi's sprite position, facing right.
; The pitcher's path and Yoshi's pitcher frames switch on together (!eg_pitcher; gfx/exgfx.toml sheet `yoshipitch`,
; gfx/sprites/yoshi_pitch_*.toml): the egg in the frames' hand, moved with his head block, facing left x -> -x (the
; ridden picture mirrors about his sprite X + 8: gfx/src/yoshi_pitch.md). With 0 the egg is held at the tip of his
; snout and leaves from there (E-8b), facing left x -> 4 - x.
!eg_pitcher         = 1
if !eg_pitcher
!eg_set_dx          = 8         ; the pitcher's set S: tucked behind his head, the fist on its right side
!eg_set_dy          = -11       ; (gfx/src/yoshi_pitch.md "The egg")
!eg_rel_dx          = 28        ; the release point R, in front of his snout: the throw starts here, the cursor's origin
!eg_rel_dy          = -6
else
!eg_set_dx          = 24        ; E-8b: its rim just over the tip of his snout both ways (screenshots 2026-12-16)
!eg_set_dy          = 2
!eg_rel_dx          = 24
!eg_rel_dy          = 2
endif
!eg_pitch_buf       = $7E0100   ; the pitcher frames' sheet in WRAM (2 KiB, copied each room: uberasm/level/egg_gfx.asm)
!eg_ricochets       = 3
!eg_hit_yspeed      = $D0       ; a hit sprite falls like a star kill (bank_01.asm:5466-5470)
!eg_hit_xspeed      = $10
!eg_stars           = 2         ; a red egg's prize
!eg_stars_cap       = 99
!eg_hitstop_frames  = 3         ; a kill freezes the 3 frames after it (TASTE.md "Impact")
!eg_shake_frames    = 6         ; a red egg's kill also shakes the ground (vanilla's 2 px, $1887)

; --- Numbers (design/pillars.md "Egg rules"; Yoshi's Island's in design/eggs.md)
!eg_max             = 6
!eg_ground_step     = 22        ; 1.375 px of horizontal travel per ground sample (YI $0160 / 256), 1/16 px
!eg_body_dy         = 16        ; a sample is Yoshi's sprite position + (0, 16)
!eg_new_delay       = 1         ; a new egg starts at Yoshi and slides back
!eg_pop_xspeed      = $10       ; a popped egg: 1 px per frame away from Yoshi's facing
!eg_pop_yspeed      = $C0       ; -4 px per frame
!eg_drop_xspeed     = $08       ; Yoshi gone: per line position, away from him
!eg_loose_frames    = 255
!eg_loose_blink     = 64
!eg_loose_nograb    = 32
!eg_lay_frames      = 16        ; a laid egg hops 8 px up and down over its first 16 frames (!1558, drawing only)
!eg_lay_sound_at    = 8         ; ... and "Egg laid" sounds when 8 are left: 9 frames after the gulp (the egg runs from the next)
!eg_berry_yspeed    = $D8       ; a berry's reward pops up out of Yoshi's mouth (E-13)

; --- Art (design/eggs.md "Egg art"): vanilla's Yoshi egg and shell piece; our cursor (uberasm/level/egg_gfx.asm)
!eg_tile            = $00       ; page 1 $00: vanilla's Yoshi egg in GFX13 (the 16x16 sprite $2C draws, bank_01.asm:16057-16062)
!eg_tile_palace     = $02       ; page 1 $02 in switch palace rooms (SP3 GFX0D), where the flat switch draws $00: a copy
!eg_no_tile         = $FF       ; no egg tiles in this room (SP3 neither GFX13 nor GFX0D): eggs are not drawn
!eg_page            = $01
!eg_cursor_tile     = $69       ; page 0 $69: the cursor's quarter, drawn 4 times with flips (`eggcursor`)
!eg_cursor_prop     = $08       ; page 0, palette 4 (red)
!eg_cursor_blink    = $04       ; page 0, palette 2 (yellow): the blink's other colour, every 4 frames (E-15)
!eg_trail_sparkle   = $05       ; minor extended sprite $05, the star sparkle (CODE_028ED2): the thrown egg's trail
!eg_trail_every     = 2         ; a sparkle every 2nd frame of the flight (16 px apart at the throw speed)
!eg_trail_frames    = $13       ; its timer: 4 frames big, 8 a sparkle, 8 a dot (StarSparkleTiles, bank_02.asm:1904-1905)
!eg_shell           = $03       ; minor extended sprite $03 (CODE_028E7E) draws OBJ $16F: vanilla's shell piece

; --- Sounds (design/sfx.md): our MML in music/1DF9, music/1DFC, listed in music/Addmusic_sound effects.txt (free IDs:
; SMW-051). The hit keeps vanilla's kick (CODE_01AB6F plays it).
!eg_sfx_up          = $38       ; $1DFC: the egg comes up to Yoshi's mouth; a loose egg taken back
!eg_sfx_tick        = $2F       ; $1DF9: the cursor ticks every 8 aim frames
!eg_sfx_throw       = $30       ; $1DF9
!eg_sfx_ricochet    = $31       ; $1DF9: + ricochet - 1, so the pings rise ($31-$33)
!eg_sfx_break       = $39       ; $1DFC
!eg_sfx_stars       = $3A       ; $1DFC: a red egg's 2 bonus stars
!eg_sfx_down        = $3B       ; $1DFC: an aim cancelled, the egg back in the line
!eg_sfx_empty       = $3D       ; $1DFC: A on Yoshi with no egg to bring up
!eg_sfx_laid        = $36       ; $1DF9: a laid egg pops out of Yoshi's back (E-13), 9 frames after the gulp
!eg_sfx_spit        = $20       ; $1DF9: vanilla's Yoshi spit, as a berry's reward pops out of his mouth (E-13)
!eg_tick_mask       = $07       ; a tick when the frame counter & this = 0

endif
