# Yoshi Unleashed RAM (hack variables)

Machine-read by core/lua/rf.lua, like the pack's RAM.md: ``| `name` | `$7Exxxx` | bytes | meaning | source |``.
Only addresses this hack owns. Vanilla addresses belong in the pack's RAM.md.

| Name | Address | Bytes | Meaning | Source |
|---|---|---|---|---|
| `fl_st` | `$003600` | 1 | Flutter state: 0 used (a fresh B press re-arms it), 1 armed, 2 kicking | shared/flutter.asm; I-RAM `$3600-$36FF` "Empty. Cleared on reset" (SA1-Pack-140 docs/I-RAM.html:355-356, cleared by sa1.asm:255-260); no installed tool references `$36xx` (grep 2026-12-16); reset at every level start by uberasm/gamemode/flutter.asm |
| `fl_v256` | `$003601` | 2 | Speed while kicking, 1/256 px per frame, + = down; `$7D` = this >> 4 | shared/flutter.asm (same block) |
| `fl_cd` | `$003603` | 1 | Cooldown frames left (18; 24 with a caped rider; 20 after a ceiling) | shared/flutter.asm |
| `fl_used` | `$003604` | 1 | 1 = this airtime had its first flutter (no Perfect Flutter any more) | shared/flutter.asm |
| `fl_ext` | `$003605` | 1 | 1 = the next or running flutter is extended (after a bounce) | shared/flutter.asm |
| `fl_rel` | `$003606` | 1 | 1 = B was released since takeoff | shared/flutter.asm |
| `fl_last_v` | `$003607` | 1 | `$7D` the kick wrote last frame | shared/flutter.asm |
| `fl_bounce` | `$003608` | 1 | 1 = BoostMarioSpeed ran since the last physics frame (a stomp) | shared/flutter.asm; src/hooks/flutter_bounce.asm |
| `fl_perfect` | `$003609` | 1 | 1 = the running flutter is a Perfect Flutter | shared/flutter.asm |
| `fl_count` | `$00360A` | 1 | Flutters started since power-on, wraps (tests) | shared/flutter.asm |
| `fl_anim` | `$00360B` | 1 | 1 = uberasm/gamemode/flutter.asm `end:` is showing a kick | shared/flutter.asm |
| `fl_kick_t` | `$00360C` | 1 | Frames left in the current kick pose (3 per pose) | shared/flutter.asm |
| `fl_kick_p` | `$00360D` | 1 | Kick pose 0..2 | shared/flutter.asm |
| `eg_count` | `$003620` | 1 | Eggs in the line, 0-6 | shared/eggs.asm; I-RAM `$3600-$36FF` "Empty. Cleared on reset" (SA1-Pack-140 docs/I-RAM.html:355-356, cleared by sa1.asm:255-260), after the flutter's `$3600-$360D`; no installed tool references `$36xx` (grep 2026-12-16); reset at every level and room start by uberasm/gamemode/eggs.asm |
| `eg_aim` | `$003621` | 1 | Aim state, 0 idle (E-3) | shared/eggs.asm |
| `eg_timer` | `$003622` | 1 | Frames left in the aim state (E-3) | shared/eggs.asm |
| `eg_held` | `$003623` | 1 | Slot + 1 of the held egg, 0 none (E-3) | shared/eggs.asm |
| `eg_press` | `$003624` | 1 | 1 = the egg button was pressed this frame (E-3) | shared/eggs.asm |
| `eg_trail_i` | `$003625` | 1 | Newest trail sample, 0-127 | shared/eggs.asm |
| `eg_trail_acc` | `$003626` | 1 | Horizontal travel since the last ground sample, 1/16 px | shared/eggs.asm |
| `eg_prev_x` | `$003627` | 2 | Yoshi's X last frame | shared/eggs.asm |
| `eg_trail_ok` | `$003629` | 1 | 1 = the trail holds this room's samples | shared/eggs.asm |
| `eg_platform` | `$00362A` | 1 | 1 = Mario is on a sprite platform: every target delay is 1 | shared/eggs.asm |
| `eg_made` | `$00362B` | 1 | Eggs laid since power-on, wraps (tests) | shared/eggs.asm; src/eggs/swallow.asm |
| `eg_popped` | `$00362C` | 1 | Eggs pushed out of a full line since power-on, wraps (tests) | shared/eggs.asm |
| `eg_angle` | `$00362D` | 2 | The cursor's angle, Yoshi's Island units 0..`$2E00` (-45 to +84.4 deg) | shared/eggs.asm |
| `eg_aspeed` | `$00362F` | 2 | The cursor's sweep, `$00C0` or `$FF40` a frame | shared/eggs.asm |
| `eg_radius` | `$003631` | 2 | Grows `$30` a frame while aiming (distance = min(48 + this / 8, 72) px) | shared/eggs.asm |
| `eg_cx` | `$003633` | 2 | The cursor's centre, level X | shared/eggs.asm |
| `eg_cy` | `$003635` | 2 | The cursor's centre, level Y | shared/eggs.asm |
| `eg_down_t` | `$003637` | 1 | Frames Down has been held while aiming (8 cancel) | shared/eggs.asm |
| `eg_buffer` | `$003638` | 1 | 1 = A was pressed during the wind-up | shared/eggs.asm |
| `eg_cancel` | `$003639` | 1 | 1 = uberasm/gamemode/eggs.asm `main:` saw a cancel this frame | shared/eggs.asm |
| `eg_thrown` | `$00363A` | 1 | Eggs thrown since power-on, wraps (tests) | shared/eggs.asm |
| `eg_hits` | `$00363B` | 1 | Sprites killed by eggs since power-on, wraps (tests) | shared/eggs.asm |
| `eg_breaks` | `$00363C` | 1 | Eggs broken on a 4th surface since power-on, wraps (tests) | shared/eggs.asm |
| `eg_gfx_tile` | `$00363D` | 1 | The egg's OBJ tile on page 1 in this room: `$00` (GFX13), `$02` (switch palace rooms) or `$FF` (no egg tiles: eggs not drawn); set by uberasm/level/egg_gfx.asm init:, not cleared by eggs.asm init: | shared/eggs.asm; design/eggs.md "Egg art" |
| `eg_hitstop` | `$00363E` | 1 | A kill's freeze: frames left + 1 while it holds `$9D` and `$13FB` (pixi/sprites/egg.asm Hitstop sets 4, uberasm/gamemode/eggs.asm main: counts down and lets go at 0; init: lets go of a freeze a room change cut short) | shared/eggs.asm; design/eggs.md "A thrown egg" |
| `eg_trail_x` | `$418B00` | 256 | Trail: 128 words, Yoshi's sprite X | shared/eggs.asm; BW-RAM `$41:8AFF-$41:9FFF` free (packs/smw/RAM.md "Free RAM", SA1-Pack-140 docs BW-RAM:197-198), never cleared: eggs.asm end: fills it on the first frame of each room |
| `eg_trail_y` | `$418C00` | 256 | Trail: 128 words, Yoshi's sprite Y + 16 | shared/eggs.asm (same block) |
| `eg_trail_f` | `$418D00` | 128 | Trail flags per sample: bit 0 = written in the air, bit 1 = written in a pipe animation ($71 = 5 or 6: its eggs draw behind the foreground) | shared/eggs.asm (same block) |
| `eg_save_n` | `$003640` | 1 | Carried eggs: how many come into the next room (the line + a held egg), 0-6 | shared/eggs.asm; I-RAM `$3600-$36FF` as `eg_count`; kept through level and room starts, cleared by a death, a room without Yoshi and the file select (uberasm/gamemode/eggs.asm, eggs_reset.asm) |
| `eg_save_c` | `$003641` | 6 | Carried eggs: their colours, front first | shared/eggs.asm |
| `eg_respawn` | `$003647` | 1 | 1 = this room started with Yoshi carried: the saved eggs come back when he shows up | shared/eggs.asm |
| `eg_cache_ok` | `$003648` | 1 | 1 = `eg_cache` holds vanilla's egg and shell piece (set in the first GFX13 room since power-on) | shared/eggs.asm; I-RAM `$3600-$36FF` as `eg_count` (cleared on reset only) |
| `eg_cache` | `$7E0F00` | 160 | Vanilla's Yoshi egg (OBJ `$100/$101` then `$110/$111`, 64 bytes each) and shell piece (`$16F`, 32), read from VRAM by uberasm/level/egg_gfx.asm for the switch rooms | shared/eggs.asm; WRAM `$7E:0010-$0FFF` "Empty. Not cleared." (SA1-Pack-140 docs/W-RAM.html); S-CPU only; no installed tool names `$7E0Exx`/`$7E0Fxx` (grep 2026-12-16) |
| `eg_pitch_buf` | `$7E0100` | 2048 | Yoshi's pitcher frames (design/eggs.md "Hold and throw"): the `yoshipitch` sheet, 16 tiles wide, copied by uberasm/level/egg_gfx.asm at every room load once `!eg_pitcher` is 1; Yoshi's head and body DMA read it | shared/eggs.asm; WRAM `$7E:0010-$0FFF` as `eg_cache`; S-CPU only |
| `pd_state` | `$003650` | 1 | Ground pound state: 0 idle, 1-6 the flip, 7 the hang then the drop, 8 impact, 9-11 squash, 12 recover (Yoshi's Island's) | shared/pound.asm; I-RAM `$3600-$36FF` "Empty. Cleared on reset" (SA1-Pack-140 docs/I-RAM.html:355-356, cleared by sa1.asm:255-260), after the eggs' `$3620-$3648`; no installed tool references `$36xx` (grep 2026-12-16); reset at every level and room start by uberasm/gamemode/pound.asm |
| `pd_timer` | `$003651` | 1 | Frames left in the pound state | shared/pound.asm |
| `pd_count` | `$003652` | 1 | Airborne frames of Down alone (0-8); `$FF` = latched (Down held from the ground or through an aim) | shared/pound.asm |
| `pd_buffer` | `$003653` | 1 | 1 = B pressed in the landing: pressed again on the first free frame | shared/pound.asm |
| `pd_started` | `$003654` | 1 | Pounds started since power-on, wraps (tests) | shared/pound.asm |
| `pd_impacts` | `$003655` | 1 | Pound impacts since power-on, wraps (tests) | shared/pound.asm |
| `pd_kills` | `$003656` | 1 | Enemies crushed by a drop since power-on, wraps (tests) | shared/pound.asm |
| `pd_breaks` | `$003657` | 1 | Turn blocks shattered by a drop since power-on, wraps (tests) | shared/pound.asm |
| `pd_hits` | `$003658` | 1 | Blocks hit from above by a drop since power-on, wraps (tests) | shared/pound.asm |
| `pd_ends` | `$003659` | 1 | How the last pound ended: 1 landing, 2 bounce, 3 ride over, 4 water/animation/goal/wings, 5 new room | shared/pound.asm |
| `pd_spark` | `$00365A` | 1 | Drop frames since the last sparkle | shared/pound.asm |
| `pd_step` | `$00365B` | 1 | The flip step or drawn frame the draw hook placed this frame, by the state the draw shows: 0 none, 1 tuck, 2 quarter, 3 half, 4 three quarters, 5 the drop pose, 6 the squash | shared/pound.asm |
| `pd_rot_ok` | `$00365C` | 1 | 1 = the quarter-turned blocks are in WRAM (once per power-on) | shared/pound.asm |
| `pd_spark_i` | `$00365D` | 1 | The next sparkle's offset, 0-7 | shared/pound.asm |
| `pd_drill` | `$00365E` | 1 | The landing pass: turn blocks shattered under Yoshi's feet this landing | shared/pound.asm |
| `pd_held` | `$00365F` | 1 | The landing pass: a foot still held up by a tile this landing | shared/pound.asm |
| `pd_shown` | `$003660` | 1 | The step or frame uberasm/gamemode/pound.asm end: showed last: 1 tuck, 2 quarter, 3 half, 4 three quarters, 5 the drop pose, 6 the squash (tests) | shared/pound.asm |
| `pd_ox` | `$003662` | 8 | PoundDraw's scratch (SA-1, inside DrawMarioAndYoshi): the 4 blocks' screen X, words | shared/pound.asm |
| `pd_oy` | `$00366A` | 8 | ... their screen Y, words | shared/pound.asm |
| `pd_px` | `$003672` | 2 | ... the turn's centre X | shared/pound.asm |
| `pd_py` | `$003674` | 2 | ... the turn's centre Y | shared/pound.asm |
| `pd_rot_buf` | `$7E0900` | 768 | The flip's quarter-turned blocks: Yoshi's head, his duck body, small Mario's riding top and bottom, big's (128 bytes each: top row, bottom row), turned once per power-on by uberasm/level/pound_gfx.asm; Yoshi's and Mario's dynamic tile DMA read them | shared/pound.asm; WRAM `$7E:0010-$0FFF` "Empty. Not cleared." (SA1-Pack-140 docs/W-RAM.html), after the pitcher frames' `$7E0100-$08FF`; S-CPU only |
| `pd_turn_rows` | `$7E0E00` | 32 | uberasm/level/pound_gfx.asm's scratch: 16 turned rows while it works | shared/pound.asm (same block) |
| `pd_art_top` | `$7E0C00` | 192 | The pound's drawn frames (gfx/src/yoshi_pound.md), top rows: the `yoshipound` sheet's tiles `$00-$05` (look `$00`, shut `$02`, flat `$04`), copied by uberasm/level/pound_gfx.asm at every room load; Yoshi's head and body DMA read them | shared/pound.asm (same block) |
| `pd_art_bot` | `$7E0D00` | 192 | ... their bottom rows: the sheet's tiles `$10-$15` | shared/pound.asm (same block) |
