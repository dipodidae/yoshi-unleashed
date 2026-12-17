; =============================================================================
; Yoshi Unleashed: ground pound state and numbers, shared by src/ (asar) and uberasm/
; ./rf build copies shared/ into every tool's scratch folder (packs/smw/README.md): UberASM files include
; "../shared/pound.asm", src/ includes it by its relative path (CORE-007).
; Spec: design/pound.md. Rules and numbers: design/pillars.md "Pound rules". RAM rows + citations: RAM.md.
; =============================================================================
if not(defined("pound_defs"))
!pound_defs = 1

; --- State: I-RAM $3650-$3675, after the eggs' $3620-$3648. Both CPUs: the physics and the hooks run on the SA-1,
; uberasm/gamemode/pound.asm on the S-CPU (SMW-062). Cleared on reset only; pound.asm init: resets the pound on every
; level and room start.
!pd                 = $3650
!pd_state           = !pd+0     ; 0 idle; 1-6 the flip, 7 the hang then the drop, 8 impact, 9-11 squash, 12 recover
!pd_timer           = !pd+1     ; frames left in the state (Yoshi's Island's table, src/pound/pound.asm Times)
!pd_count           = !pd+2     ; airborne frames of Down alone, 0-8; !pd_latched = Down held from the ground
!pd_buffer          = !pd+3     ; a kept B: 1 = pressed in the landing; in the drop, the frames its window has left
                                ; (!pd_late_jump); non-zero at state 12: pound.asm main: presses it on the first free frame
!pd_started         = !pd+4     ; pounds started since power-on, wraps (tests)
!pd_impacts         = !pd+5     ; impacts since power-on, wraps (tests)
!pd_kills           = !pd+6     ; enemies crushed by a drop since power-on, wraps (tests)
!pd_breaks          = !pd+7     ; turn blocks shattered by a drop since power-on, wraps (tests)
!pd_hits            = !pd+8     ; blocks hit from above by a drop since power-on, wraps (tests)
!pd_ends            = !pd+9     ; how the last pound ended: !pde_* (tests)
!pd_spark           = !pd+10    ; drop frames since the last sparkle
!pd_step            = !pd+11    ; the flip step or drawn frame src/pound/pound.asm PoundDraw placed this frame (!pdf_*)
!pd_rot_ok          = !pd+12    ; 1 = the quarter-turned blocks are in WRAM (uberasm/level/pound_gfx.asm, once per reset)
!pd_spark_i         = !pd+13    ; the next sparkle's offset, 0-7
!pd_drill           = !pd+14    ; Land: turn blocks shattered under the feet this landing (the vanilla calls take $00-$0F)
!pd_held            = !pd+15    ; Land: a foot still held up by a tile this landing
!pd_shown           = !pd+16    ; the step or frame uberasm/gamemode/pound.asm end: showed last (!pdf_*; tests)
!pd_ox              = !pd+18    ; PoundDraw's scratch: 4 words, the blocks' screen X (Mario top, bottom, Yoshi head, body)
!pd_oy              = !pd+26    ; ... 4 words, their screen Y
!pd_px              = !pd+34    ; ... 2 bytes: the turn's centre X
!pd_py              = !pd+36    ; ... 2 bytes: its centre Y (I-RAM $3650-$3675 in all)

; --- WRAM (bank $7E, S-CPU only; SA-1 Pack W-RAM.html: $7E:0010-$0FFF "Empty. Not cleared."), after the pitcher frames'
; $7E0100-$08FF (shared/eggs.asm): Yoshi's and Mario's dynamic tiles are DMA'd from bank $7E (MarioGFXDMA)
!pd_rot_buf         = $7E0900   ; 6 blocks x 128 bytes (top row 64, bottom row 64): the flip's quarter-turned blocks
!pd_turn_rows       = $7E0E00   ; 32 bytes: uberasm/level/pound_gfx.asm's turned rows while it works
!pd_art_top         = $7E0C00   ; the drawn frames (gfx/exgfx.toml `yoshipound`): their top rows (sheet tiles $00-$05)
!pd_art_bot         = $7E0D00   ; ... and their bottom rows (sheet tiles $10-$15), copied at every room load
!pd_art_bytes       = 192       ; 6 tiles a row: look, shut, flat (gfx/src/yoshi_pound.md)

; --- The blocks the flip turns (WRAM sources, 16-tile-wide sheets: a block's bottom row is +$200). Yoshi: his head
; (OBJ $00 in his air frame, $8500) and his duck body (frame 4, tile $22: $8940) (bank_01.asm:14810-14836, :14878);
; Mario riding (pose $20, CODE_00CDAD bank_00.asm:8971-8986): small blocks $E0 / $F0, big $61 / $C0 (DATA_00E00C/
; E0CC, :11145-11194; big's for cape and fire too), at $2000 + (block & $F7) * 64 + (block & 8) * 2048 (CODE_00F636,
; :13558-13608). In the buffer in this order:
!pd_rot_head        = !pd_rot_buf+$000
!pd_rot_body        = !pd_rot_buf+$080
!pd_rot_small       = !pd_rot_buf+$100  ; top block, then its bottom block at +$80
!pd_rot_big         = !pd_rot_buf+$200
!pd_src_head        = $8500
!pd_src_duck        = $8940     ; also the tuck: his duck body, shown in the air for the flip's upright steps
!pd_src_air         = $8640     ; his air body (frame 2, tile $0A): the tuck replaces only this or his rising body
!pd_src_rise        = $8A00     ; (frame 5, tile $28)

; --- States (Yoshi's Island's: the handoff's "Phase-by-phase breakdown")
!pds_idle           = 0
!pds_hang           = 7         ; the hang (timer running), then the drop (timer 0) until the landing
!pds_impact         = 8
!pds_free           = 12        ; recover: the pad is free; held while Down alone is held

; --- How a pound ended (!pd_ends)
!pde_none           = 0
!pde_land           = 1         ; its landing frames ran out
!pde_bounce         = 2         ; BoostMarioSpeed (a spiky or bouncy enemy), or airborne again in the landing
!pde_ride           = 3         ; Mario is no longer riding Yoshi
!pde_halt           = 4         ; water, an animation ($71), the goal, wings, cape flight
!pde_room           = 5         ; a new level or room started

; --- Numbers (design/pillars.md "Pound rules")
!pd_hold            = 8         ; airborne frames of Down alone that start it (YI)
!pd_latched         = $FF
!pd_speed           = $7F       ; the drop: 7.94 px a frame (YI $0800 / 16 = $80 does not fit a signed 4.4 speed)
!pd_air             = $24       ; $72 while falling (vanilla: CODE_00D928, bank_00.asm:10451-10456)
!pd_crush_stop      = 3         ; frames the game holds after a crush (the eggs' hitstop, TASTE.md "Impact")
!pd_break_stop      = 2         ; ... after a turn block shatters under the drop
!pd_shake           = 8         ; the impact's ground shake, frames (vanilla's 2 px pattern; /juice: under 10 frames)
!pd_impact_stop     = 3         ; frames the game holds after the impact (TASTE.md "Impact": a beat of hitstop)
!pd_star_frames     = 4         ; the impact's flash: vanilla's contact star at his feet, 4 frames + the 3 held (it
                                ; stands still in a hold): 7, under /juice's 8
!pd_late_jump       = 6         ; a B press up to this many frames before the impact is kept, as one in the landing
!pd_squat           = 9         ; YoshiDuckTimer on the impact: his squat through the hold and the landing (states 8-12;
                                ; it counts down in the hold's frames too)
!pd_spark_frames    = $13       ; the drop's sparkle: 4 frames big, 8 a sparkle, 8 a dot (as the thrown egg's trail)
!pd_cam_vanilla     = 5         ; vanilla's camera goes down at most 5 px a frame (DATA_00F6A7, bank_00.asm:13617-13618)
!pd_cam_speed       = 8         ; ... in a pound (states 7-12) up to 8: the drop's 7.94 (design/pound.md "Camera")

; --- Flip steps and drawn frames (!pd_step): what PoundDraw placed this frame, by the state the draw shows
!pdf_none           = 0
!pdf_tuck           = 1         ; upright, his duck body (the tuck)
!pdf_quarter        = 2         ; 90 degrees forward: the quarter-turned blocks
!pdf_half           = 3         ; 180: vanilla's blocks, both flips
!pdf_three          = 4         ; 270: the quarter-turned blocks, both flips
!pdf_drop           = 5         ; states 6-7: his head looking down, his rising body (legs straight down)
!pdf_squash         = 6         ; states 8-11: his eye shut, his duck body with the shoe pressed flat

; --- Sounds (design/sfx.md)
!pd_sfx_flip        = $37       ; $1DF9: ours, "Pound flip", on the trigger frame
!pd_sfx_impact      = $09       ; $1DFC: vanilla's kapow (SFX_KAPOW, the cape's ground pound: bank_00.asm:12627-12632)
!pd_sfx_thud        = $38       ; $1DF9: ours, "Pound thud", the same kapow on the other port (a block's sound has $1DFC)

endif
