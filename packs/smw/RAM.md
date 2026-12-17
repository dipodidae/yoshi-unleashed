# Super Mario World (US 1.0) RAM map, vanilla + SA-1

Every row cites a source (file:line at the pins in `pack.toml`). **Machine-read** by `core/lua/rf.lua`: rows of the
form ``| `name` | `$addr` | bytes | ...``. Column 2 is the **SA-1 build** address as the S-CPU bus sees it (our hacks
run on the SA-1 base; rf.lua reads I-RAM/BW-RAM through the bus), column 3 the size, column 4 the **vanilla**
WRAM address. Hack-specific variables go in the hack's own `RAM.md`.

**SA-1 column.** Our hacks run on an SA-1 Pack 1.40 base, where most of this RAM **moves** (the SA-1 CPU cannot
reach WRAM). Column 2 is the 24-bit **S-CPU bus** address of the same variable in the SA-1 build:
- `$0030xx` / `$0032xx`-`$0034xx`: I-RAM. In code, the low 16 bits work in any bank `$00-$3F`/`$80-$BF`, from
  both CPUs; DP variables stay `LDA $19` because both CPUs run with D = `$3000` (`remap/dp.asm:21-22`).
- `$40xxxx`: BW-RAM. `$400100-$401FFF` is also mirrored at `$6100-$7FFF` (what the tools' `!addr` = `$6000`
  means, `uber_defines.asm:16`, `gps144/defines.asm:22`).
- Sprite tables have **22 slots** on SA-1 (12 vanilla): `pixi sa1def.asm:95` (`!SprSize = $16`),
  `uber_defines.asm:20` (`!sprite_slots = 22`).

> rf.lua reads column 2 through the S-CPU bus for I-RAM/BW-RAM (`core/lua/rf.lua` `locate`), WRAM directly.

Sources:
- **R** = `vendor/smw/SMWDisX/rammap.asm` (labels + comments; assembles byte-identical, SMW-002)
- **B0/B1/B3/B7** = `vendor/smw/SMWDisX/bank_00.asm` / `bank_01.asm` / `bank_03.asm` / `bank_07.asm` (code that proves the use)
- **C** = `vendor/smw/snesrev-smw/src/variables.h` (C reimplementation, cross-check)
- **MM** = `.tools/smw/SA1-Pack-140/docs/memory-map-summary.html`; **IR** = `docs/I-RAM.html`;
  **BW** = `docs/BW-RAM.html`; **WR** = `docs/W-RAM.html`; **SR** = `docs/Sprite-Remap.html`
- **SD** = `.tools/smw/pixi_v1.43/asm/sa1def.asm` (PIXI's vanilla/SA-1 sprite-table pairs)
- SA-1 rules used by most rows: DP `$0000-$00FF` → `$3000-$30FF` (MM:193-194); `$0100-$1FFF` → `$6100-$7FFF`
  (MM:198-199) = `$40:0100-$40:1FFF` (BW:15, BW:46, BW:98). Rows citing **DP** or **ABS** use these. The SA-1 cannot read WRAM at all (MM:112, WR:10).

## Frame and game state

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `lag_flag` | `$003010` | 1 | `$7E0010` | Non-zero after NMI; the main loop runs a pass when set and clears it at the end of the pass | R:26-32 (`LagFlag`); B0:50-55; C:38; DP |
| `frame_counter` | `$003013` | 1 | `$7E0013` | Global frame counter, +1 per logic pass (not on lag frames); used by the determinism test | R:48-53 (`TrueFrame`); B0:53 (`INC.B TrueFrame`); C:41; DP |
| `frame_counter_eff` | `$003014` | 1 | `$7E0014` | Frame counter that stops while paused or while `$9D` is set | R:55-60 (`EffFrame`); B0:7902-7904 (`LDA SpriteLock : BNE` skips the `INC`); C:42; DP |
| `game_mode` | `$400100` | 1 | `$7E0100` | Game mode, index into the RunGameMode table. `$14` = level, `$0E` = overworld, `$11` = load level (full list: SITES.md) | R:978-1021 (`GameMode`, `!GameMode_Level = 20` at R:1002); B0:2180-2224; C:164; ABS |
| `sprite_lock` | `$00309D` | 1 | `$7E009D` | Freeze flag: locks sprites, animation and timers. **Vanilla rewrites it every frame** in horizontal-scroll levels (`$9D = $13FD`, B0:8998-9003, called from the normal player state at B0:8851) | R:911-914 (`SpriteLock`); C:146; SA-1 keeps it at `$309D`: `remap/dp.asm:14-15` |
| `player_frozen` | `$4013FB` | 1 | `$7E13FB` | Non-zero: the player routine is skipped entirely (so `$9D` is not rewritten). The keyhole sets both this and `$9D` | R:1497 (`PlayerIsFrozen`); B0:7898-7900, B0:7845-7846; C:360; ABS |
| `keyhole_timer` | `$401434` | 1 | `$7E1434` | Non-zero while the keyhole sequence runs; the keyhole also `INC`s `$13FB` and `$9D` | R:1558 (`KeyholeTimer`); B1:13251-13255; ABS |
| `camera_scrolling` | `$4013FD` | 1 | `$7E13FD` | Non-zero while an L/R screen scroll is moving; copied into `$9D` each frame (see `sprite_lock`) | R:1499 (`CameraIsScrolling`); B0:9001-9003, B0:9035; C:362; ABS |
| `horiz_scroll_setting` | `$401411` | 1 | `$7E1411` | Layer 1 horizontal scroll setting; non-zero enables the L/R scroll and the `$9D` rewrite | R:1527 (`HorizLayer1Setting`); B0:8999-9000; C:380; ABS |
| `pause_flag` | `$4013D4` | 1 | `$7E13D4` | Non-zero while the game is paused | R:1464 (`PauseFlag`); B0:4448-4450 (toggle), B0:4455-4456; C:326; ABS |
| `end_level_timer` | `$401493` | 1 | `$7E1493` | Goal/end-of-level timer; non-zero while the level is ending | R:1638 (`EndLevelTimer`); B0:4424, B0:8846-8848; C:456; ABS |
| `translevel` | `$4013BF` | 1 | `$7E13BF` | Translevel number of the current level (rammap reserves 2 bytes; vanilla code reads the low byte) | R:1445 (`TranslevelNo: skip 2`); B0:4474 (`LDY.W TranslevelNo`); C:308 (`ow_level_number_lo`); ABS |
| `sublevel_count` | `$40141A` | 1 | `$7E141A` | Sublevels entered since the level was entered from the overworld | R:1535 (`SublevelCount`); C:386 (`counter_sublevels_entered`); ABS |
| `midway_flag` | `$4013CE` | 1 | `$7E13CE` | Midway point reached in this level | R:1458 (`MidwayFlag`); C:320 (`flag_got_midpoint`); ABS |
| `player_char` | `$400DB3` | 1 | `$7E0DB3` | Current player: 0 = Mario, 1 = Luigi | R:1369 (`PlayerTurnLvl`); B0:818-820 (selects the controller); C:231 (`player_current_character`); ABS |
| `uber_level` | `$40010B` | 2 | `$7E010B` | Current level number, kept by UberASM / LM | `UberASMTool21/asm/base/main.asm:12,19-21`; BW:51; ABS |
| `ow_override` | `$400109` | 1 | `$7E0109` | Translevel to load instead of the overworld tile (file select sets the intro level; non-zero bypasses the tile lookup). Tests write it to enter a level from cold boot | R:1033-1036 (`OverworldOverride`); B0:3389-3390; `bank_05.asm:7168-7169`, `:7217-7228` (CODE_05D8A2); ABS |
| `ow_submap` | `$401F11` | 1 | `$7E1F11` | Player 1's overworld submap (0 main map, 1 Yoshi's Island, ...); picks the level number's high byte when the override is used | R:2049 (`OWPlayerSubmap: skip 2`, address from the `skip` sizes after `$1E8E`); `bank_05.asm:7224-7228`; constants.asm:270-276; ABS |
| `ow_player_anim` | `$401F13` | 2 | `$7E1F13` | Player 1's overworld animation (player 2 at +2): `$00` up, `$02` down, `$04` left, `$06` right, `+$08` in water, `$10`/`$12` entering a level (dry/water), `$14`/`$16` climbing; even values only; index into OWPlayerTiles (`* $10`) | R:2050 (`OWPlayerAnimation: skip 4`); `bank_04.asm:883-1019`, :1788-1798, :1898-1901, :2535-2549; C:846; ABS |
| `saved_player_powerup` | `$400DB8` | 1 | `$7E0DB8` | Player 1's powerup on the overworld (player 2 at +1; values as `powerup`); copied into `powerup` on level entry and saved back at level end | R:1372 (`SavedPlayerPowerup: skip 2`); `bank_04.asm:1804-1805`, `bank_00.asm:4278-4279`; C:234 (`players_power_up`); ABS |
| `saved_player_yoshi` | `$400DBA` | 1 | `$7E0DBA` | Player 1's Yoshi colour on the overworld (0 none; 4/6/8/A); non-zero draws the map player on Yoshi (CODE_048CE6) | R:1373 (`SavedPlayerYoshi: skip 2`); `bank_04.asm:935-945`, `bank_00.asm:4285-4288`; C:235; ABS |
| `ow_face_timer` | `$40144E` | 1 | `$7E144E` | On the overworld: frames until an idle player turns to face down; while it is negative every idle frame sets `ow_player_anim` to `(anim & 8) | 2` (tests that force a map pose keep it at `$7F`) | R:1580 (`Layer1ScrollXPosUpd`, reused on the map); `bank_04.asm:1890-1903` (CODE_04926E), :1227 (`#$0F`); C:419 (`$144E`); ABS |

## Level loading, camera and level tiles (enter_level, Level Lab render)

Used by `packs/smw/lua/smw.lua` (`rf.smw.enter_level`) and `packs/smw/lua/render.lua`. **L** = snesrev
`src/variables.h` lines 908-918 and `src/lm.c:450-505` (the C port's model of Lunar Magic's level-load hijack);
**TP** = `.tools/smw/UberASMTool21/routines/Teleport.asm` (community teleport routine).

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `overworld_override` | `$400109` | 1 | `$7E0109` | Translevel loaded instead of the overworld's; the title screen sets it to its own level | R:1033-1036; B0:2621-2630; C:166; ABS |
| `overworld_layer1_tile` | `$4013C1` | 2 | `$7E13C1` | Overworld Layer 1 tile under the player; GM10 skips "MARIO START!" when it is Yoshi's House (`$56`) | R:1446 (`OverworldLayer1Tile`); B0:2605-2607; constants.asm:162; SA-1 `remap/addr.asm` `$0096A2` = `$73C1` |
| `upload_mario_start` | `$40143A` | 1 | `$7E143A` | Set when the level-entry text ("MARIO START!", "BONUS GAME") is loaded; the NMI then uploads its letters over OBJ tiles `$00-$05 $10-$15 $4A-$4F $5A-$5F`; GM12 clears it | R:1562; B0:5227 (set), B0:266-269 + B0:5119-5155 (upload), B0:4857 (clear); `remap/addr.asm` `$00A8BD` = `$743A` |
| `exit_table_lo` | `$4019B8` | 32 | `$7E19B8` | Screen exits: destination level low byte, one per screen | R:1969; B5:7101-7102 (`LDA ExitTableLow,X`); C:765; SA-1 `remap/addr.asm:26307-26314` (`$79B8`); TP:27 |
| `exit_table_hi` | `$4019D8` | 32 | `$7E19D8` | Screen exits: bit 0 = level high bit, bit 1 = secondary exit, bit 2 = set by LM-style exits (TP ORs `$04`) | R:1970; C:766; `remap/addr.asm:26345-26347`; TP:28-30 |
| `timer_hundreds` | `$400F31` | 1 | `$7E0F31` | Level timer, hundreds digit (tens `$0F32`, ones `$0F33`); loaded from the header only when `sublevel_count` = 0 | R:1420; B5:609-614; C:276; ABS |
| `timer_tens` | `$400F32` | 1 | `$7E0F32` | Level timer, tens digit | R:1421 (`InGameTimerTens`); ABS |
| `timer_ones` | `$400F33` | 1 | `$7E0F33` | Level timer, ones digit; the second that takes all three digits to 0 kills Mario (a timer already at 000 does nothing) | R:1422 (`InGameTimerOnes`); B0:1572-1597; ABS |
| `sprite_tileset` | `$40192B` | 1 | `$7E192B` | Sprite GFX set of the level header (index into SPRITEGFXLIST, 4 files each); `$0B` = Switch Palace | R:1955 (`SpriteTileset`); B0:5232-5248 (`SPRITEGFXLIST`), B0:5328-5331; C:755; ABS |
| `sprite_gfx_file` | `$400101` | 4 | `$7E0101` | Sprite GFX file now in each OBJ slot, +0 = SP4 (VRAM $7800) .. +3 = SP1 ($6000); UploadSpriteGFX skips a slot whose file matches; GM03 sets all to `$FF` | R:1023-1026 (`SpriteGFXFile`); B0:5318-5357 (`DATA_00A9D2`, the `CMP`/`BEQ` skip), B0:2615-2619; C:165; ABS |
| `player_lives` | `$400DBE` | 1 | `$7E0DBE` | Lives minus one (the status bar shows +1) | R:1375; C:237; ABS |
| `screen_mode` | `$00305B` | 1 | `$7E005B` | Level layout: bit 0 = layer 1 vertical | R:471-479 (`ScreenMode`); C:90; DP |
| `last_screen_h` | `$00305E` | 1 | `$7E005E` | Horizontal levels: number of screens (camera stops at (n-1)*256) | R:497-500; B0:13690-13694; C:92; DP |
| `last_screen_v` | `$00305F` | 1 | `$7E005F` | Vertical levels: number of screens | R:502-505; B0:13703-13706; C:93; DP |
| `layer1_scroll_dir` | `$003055` | 1 | `$7E0055` | 0 = left/up, 2 = right/down: which edge the tile streamer and sprite loader fill | R:431-438; B5:819-829 (`CODE_0586F1`); C:85; DP |
| `layer2_scroll_dir` | `$003056` | 1 | `$7E0056` | Same for layer 2 | B5:853, B5:864; C:86; DP |
| `player_hidden` | `$003078` | 1 | `$7E0078` | Hide parts of the player (`$FF` = all) | R:647-660 (`PlayerHiddenTiles`); C:118; DP |
| `vert_scroll_setting` | `$401412` | 1 | `$7E1412` | Layer 1 vertical scroll setting; 0 = camera Y never follows the player | R:1528; B0:13783-13786 (`CODE_00F7F4`); C:381; ABS |
| `horiz_layer2_setting` | `$401413` | 1 | `$7E1413` | Layer 2 horizontal scroll: 0 none, 1 same as layer 1, 2 half (`CODE_00F79D`) | R:1529; B0:13733-13740; C:382; ABS |
| `vert_layer2_setting` | `$401414` | 1 | `$7E1414` | Layer 2 vertical scroll: 0 none, 1 = layer 1 Y + `$1417`, 2 half, 3 1/16 | R:1530; B0:13741-13756; C:383; ABS |
| `next_layer1_x` | `$401462` | 2 | `$7E1462` | Camera X the next frame starts from (`UpdateScreenPosition` copies it into `layer1_x`) | R:1594; B0:13650-13651; C:428; ABS |
| `next_layer1_y` | `$401464` | 2 | `$7E1464` | Camera Y, same | R:1595; B0:13652-13653; C:428; ABS |
| `level_height` | `$4013D7` | 2 | `$7E13D7` | Lunar Magic: level height in pixels (`$1B0` for a vanilla-size horizontal level) | L:918 (`lm_level_height`); `lm.c:456,466,496-497` |
| `l1_screen_lo` | `$400BF6` | 96 | `$7E0BF6` | Lunar Magic: 32 x 24-bit pointers to each screen's Map16 low bytes | L:911; `lm.c:450-457,484-485` |
| `l1_screen_hi` | `$400C56` | 96 | `$7E0C56` | Same for the high bytes | L:913; `lm.c:450-457` |
| `map16_lo` | `$40C800` | 14336 | `$7EC800` | Level tiles (Map16 number low byte), screen by screen | R:2114 (`Map16TilesLow`); B0:6595-6611 (`DATA_00BA60`, `$1B0` per screen); C:869; BW:145-147 |
| `map16_hi` | `$41C800` | 14336 | `$7FC800` | Level tiles, high byte (Map16 page) | R:2138 (`Map16TilesHigh`); BW:239-241 |

## Input (written by the NMI every frame)

SMWDisX's **comments** for these four bytes are swapped (R:62-133 calls `$15` "pressed this frame"); the code
is clear: `$15`/`$17` = held, `$16`/`$18` = newly pressed (`EOR mask : AND hold`, B0:787-832).

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `pad_hold` | `$003015` | 1 | `$7E0015` | Held: `byetudlr` (B, Y, Select, Start, Up, Down, Left, Right) | R:74 (`byetudlrHold`); B0:821-824; C:43 (`io_controller_hold1`); DP |
| `pad_press` | `$003016` | 1 | `$7E0016` | Newly pressed this frame: `byetudlr` | R:97 (`byetudlrFrame`); B0:827-830; C:44 (`io_controller_press1`); DP |
| `pad_hold2` | `$003017` | 1 | `$7E0017` | Held: `axlr0000` (A, X, L = `$20`, R = `$10`). The L/R screen scroll reads only this byte | R:117 (`axlr0000Hold`); B0:825-826; B0:9011-9019; C:45; DP |
| `pad_press2` | `$003018` | 1 | `$7E0018` | Newly pressed this frame: `axlr0000` (R = `$10`) | R:133 (`axlr0000Frame`); B0:831-832; C:46; DP |

## Player

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `powerup` | `$003019` | 1 | `$7E0019` | 0 small, 1 big, 2 cape, 3 fire | R:140-148 (`Powerup`); C:47; DP |
| `player_anim` | `$003071` | 1 | `$7E0071` | Animation that blocks input: 0 normal, 1 hurt, 2-4 power-up, 5/6 pipe, 9 death, `$0D` door/peace (list R:564-577) | R:560-563 (`PlayerAnimation`); B0:7982-7999 (dispatch); C:111; DP |
| `player_in_air` | `$003072` | 1 | `$7E0072` | Non-zero when not on the ground (`$0B` jump, `$0C` P-speed jump, `$24` falling) | R:580-587 (`PlayerInAir`); C:112; DP |
| `player_ducking` | `$003073` | 1 | `$7E0073` | Non-zero while ducking (changes the hitbox) | R:589-594 (`PlayerIsDucking`); B3:6958-6960; C:113; DP |
| `player_climbing` | `$003074` | 1 | `$7E0074` | Non-zero while climbing (net / vine), bitfield `n--shbtc` | R:596-612 (`PlayerIsClimbing`); C:114; DP |
| `player_in_water` | `$003075` | 1 | `$7E0075` | Non-zero while in water | R:615-618 (`PlayerInWater`); C:115; DP |
| `player_dir` | `$003076` | 1 | `$7E0076` | Facing: 0 left, 1 right | R:620-626 (`PlayerDirection`); C:116; DP |
| `pipe_timer` | `$003088` | 1 | `$7E0088` | Frames left in a pipe entry or exit animation (`$71` = 5/6; `$30` when riding Yoshi, else `$20`) | R:721 (`PipeTimer`); B0:13232-13233; DP |
| `pipe_action` | `$003089` | 1 | `$7E0089` | Which pipe animation: 0 enter right, 1 enter left, 2 enter down, 3 enter up (a floor pipe, Down held), 4 exit left, 5 exit right, 6 exit up, 7 exit down | R:736-745 (`PlayerPipeAction`); B0:13240; DP |
| `yoshi_in_pipe` | `$401419` | 1 | `$7E1419` | Yoshi's pipe setting while Mario rides him through a pipe (pipe action / 2 + 1); Yoshi is drawn at OBJ priority 1 then | R:1534 (`YoshiInPipeSetting`); B0:13250-13253; B1:14495-14504; ABS |
| `player_blocked` | `$003077` | 1 | `$7E0077` | Block contact `s--cudlr`; `$04` = standing on a block (on ground) | R:628-644 (`PlayerBlockedDir`); C:117; DP |
| `player_x_speed` | `$00307B` | 1 | `$7E007B` | Signed X speed, px/frame (high byte of the 4.12 word at `$7A`) | R:672-677 (`PlayerXSpeed: skip 2` at `$7A`); C:119-120; DP |
| `player_y_speed` | `$00307D` | 1 | `$7E007D` | Signed Y speed, px/frame, negative = up (high byte of the 4.12 word at `$7C`) | R:679-684 (`PlayerYSpeed: skip 2` at `$7C`); C:121-122; DP |
| `player_x` | `$003094` | 2 | `$7E0094` | Player X position in the level (next frame's position) | R:860 (`PlayerXPosNext`); B3:6949-6955; C:141; DP |
| `player_y` | `$003096` | 2 | `$7E0096` | Player Y position in the level | R:866 (`PlayerYPosNext`); B3:6971-6977; C:142; DP |
| `player_x_now` | `$0030D1` | 2 | `$7E00D1` | Player X position this frame (copied from `$94` each frame) | R:944 (`PlayerXPosNow`); B0:4542-4549; C:152; DP |
| `player_y_now` | `$0030D3` | 2 | `$7E00D3` | Player Y position this frame | R:949 (`PlayerYPosNow`); B0:4542-4549; C:153; DP |
| `layer1_x` | `$00301A` | 2 | `$7E001A` | Camera: layer 1 X scroll | R:154 (`Layer1XPos`); C:48; DP |
| `layer1_y` | `$00301C` | 2 | `$7E001C` | Camera: layer 1 Y scroll | R:160 (`Layer1YPos`); C:49; DP |
| `spr_props` | `$003064` | 1 | `$7E0064` | The level's sprite priority bits (YXPPCCCT, PP in bits 4-5; usually `$20`), from the level mode's `LevXYPPCCCTtbl`; sprites OR it into their tile properties | R:521 (`SpriteProperties`); `bank_05.asm:543-544`; DP |
| `screen_shake_timer` | `$401887` | 1 | `$7E1887` | Ground shake frames left: while non-zero, GM14 shifts layer 1 and everything drawn by +2/0/-2/0 px (timer & 3) and counts down, with no `$9D` check; the NMI adds the offset `$1888` to BG1VOFS (P-switch sets `$20`) | R:1844 (`ScreenShakeTimer`); B0:4397-4401, B0:4513-4528, B0:302-305; B1:5813-5814; C:668; ABS |
| `scroll_at_will` | `$401404` | 1 | Vertical scroll-at-will latch: with the level's vertical scroll setting 1, the camera only scrolls up while this is non-zero; it is set when Mario stands high on screen (only on the ground) and cleared when he is low on screen. Set at level load | R:1514 (`ScreenScrollAtWill`); B0:13805-13809 (clear), B0:13850-13856 (set only when not in the air), B0:2655 (level load); C:369 (`flag_scroll_up_to_player`); ABS |
| `player_pose` | `$4013E0` | 1 | `$7E13E0` | Current player image. Recomputed every frame by the player code (B0:9315 and others), which runs **after** Mario is drawn (B0:4531 draws, B0:4533 moves) | R:1475 (`PlayerPose`); C:337; ABS |
| `player_pal_ptr` | `$006D82` | 2 | `$7E0D82` | Bank-`$00` address of the player's 10 colours; DrawMarioAndYoshi sets it from `DATA_00E2A2` every frame, MarioGFXDMA uploads 20 bytes from it to CGRAM `$86` (SMW-096) | R (`PlayerPalletePtr`); B0:11324-11332, B0:4555-4567; SA-1 operand in the base: `8D 82 6D` (`$00A300+`) |
| `player_gfx_tiles` | `$006D84` | 1 | `$7E0D84` | Dynamic player DMA count (`$0A` = 5 16x16 slots); 0 = no player tiles or palette uploaded this frame | R (`PlayerGfxTileCount`); B0:4554-4556, B0:13606-13607; base `AC 84 6D` |
| `player_gfx_ptrs` | `$006D85` | 20 | `$7E0D85` | WRAM addresses (bank `$7E`) of the 5 dynamic 16x16 slots, top rows then bottom rows (+`$0A`); `$0D99` = the 8x8 for OBJ `$7F` | R (`DynGfxTilePtr`, `DynGfxTile7FPtr`); B0:4573-4606, B0:13558-13608 |
| `player_gfx` | `$7E2000` | 23808 | `$7E2000` | `MarioGraphics`: GFX32 decompressed once by GM01 (744 4bpp tiles, 16 per row); the source of every dynamic player tile (SMW-093). WRAM: S-CPU only | R:2092; B0:2300, B0:6250-6293 |
| `item_box` | `$400DC2` | 1 | `$7E0DC2` | Item box contents | R:1379 (`PlayerItembox`); C:241; ABS |
| `cape_flight` | `$401407` | 1 | `$7E1407` | Cape flight phase; non-zero while flying | R:1517 (`FlightPhase`); C:372 (`player_cape_flying_phase`); ABS |
| `spin_jump` | `$40140D` | 1 | `$7E140D` | Spin jump flag | R:1523 (`SpinJumpFlag`); C:376; ABS |
| `p_meter` | `$4013E4` | 1 | `$7E13E4` | P-meter: fills while running; capped at `$70` = full (P-speed) | R:1479 (`PlayerPMeter`); B0:10504-10514 (cap); C:341 (`player_pmeter`); ABS |
| `carrying_flag` | `$401470` | 1 | `$7E1470` | Carrying something (flag 1 of 2) | R:1601 (`CarryingFlag`); C:430; ABS |
| `carrying` | `$40148F` | 1 | `$7E148F` | Carrying an item (flag 2 of 2; the one the handoff checks) | R:1634 (`IsCarryingItem`); C:452; ABS |
| `star_timer` | `$401490` | 1 | `$7E1490` | Star power timer; non-zero = invincible | R:1635 (`InvinsibilityTimer`); B1:5433-5434 (star check before the star kill); C:453; ABS |
| `p_switch_blue` | `$4014AD` | 1 | `$7E14AD` | Blue P-switch timer | R:1665 (`BluePSwitchTimer`); C:482; ABS |
| `p_switch_silver` | `$4014AE` | 1 | `$7E14AE` | Silver P-switch timer | R:1666 (`SilverPSwitchTimer`); C:483; ABS |
| `on_off` | `$4014AF` | 1 | `$7E14AF` | ON/OFF switch state | R:1667 (`OnOffSwitch`); C:484; ABS |
| `stomp_count` | `$401697` | 1 | `$7E1697` | Consecutive-stomp combo counter (score / 1-up chain for stomps) | R:1750 (`SpriteStompCounter`); C:579; ABS |
| `coins` | `$400DBF` | 1 | `$7E0DBF` | The current player's coins; `coin_adder` feeds it one per frame (HandleCoins) | R:1376 (`PlayerCoins`); B0:1681-1688; ABS |
| `coin_adder` | `$4013CC` | 1 | `$7E13CC` | Coins still to add (Yoshi's swallow adds one: `CODE_05B34A`) | R:1456 (`CoinAdder`); B0:1682-1685; `bank_05.asm:3562-3570`; ABS |
| `bonus_stars` | `$400F48` | 2 | `$7E0F48` | Bonus stars, player 1 and 2 (100 at the goal = the bonus game) | R:1429 (`PlayerBonusStars: skip 2`); B0:1711-1721; ABS |
| `stand_on_sprite` | `$401471` | 1 | `$7E1471` | Non-zero while Mario stands on a solid sprite (platform); the sprite loop clears it first | R:1602 (`StandOnSolidSprite`); B1:115; ABS |
| `yoshi_swallow_timer` | `$4018AC` | 1 | `$7E18AC` | Non-zero while a sprite is in Yoshi's mouth; it counts down every 4 frames and swallows at 0 | R:1860 (`YoshiSwallowTimer`); B1:15263-15278, B1:15485-15488; ABS |
| `red_berries` | `$4018D4` | 1 | `$7E18D4` | Red berries Yoshi ate; the 10th resets it and makes the reward a mushroom (`$74`) | R:1891 (`RedBerriesEaten`); B1:15166-15174; ABS |
| `pink_berries` | `$4018D5` | 1 | `$7E18D5` | Pink berries Yoshi ate; the 2nd resets it and makes the reward the coin-game cloud (`$6A`) | R:1892 (`PinkBerriesEaten`); B1:15191-15197; ABS |
| `eaten_berry_type` | `$4018D6` | 1 | `$7E18D6` | The berry Yoshi is eating: 1 red, 2 pink, 3 green (+20 s); the gulp reads and clears it | R:1893 (`EatenBerryType`); B1:15163-15190; ABS |
| `egg_laid_timer` | `$4018DE` | 1 | `$7E18DE` | Vanilla's berry-egg lay: set to `$20`, it freezes the game while it counts and Yoshi lays sprite `$2C` at 2 | R:1902 (`EggLaidTimer`); B1:15199-15201, B1:14607-14667; ABS |
| `yoshi_start_eat_timer` | `$4018AE` | 1 | `$7E18AE` | Frames from a Y press to Yoshi's tongue: set to 6, and when it runs out his tongue state (`!1594,x`) goes to 1 | R:1862 (`YoshiStartEatTimer`); B1:15147-15150, B1:15280-15284; ABS |
| `yoshi_duck_timer` | `$4018AF` | 1 | `$7E18AF` | While non-zero (counted down per frame on the ground) Yoshi shows his duck frame 4 and Mario sits 4 px lower: his squat when Mario mounts him (`$0C`) | R:1863 (`YoshiDuckTimer`); B1:14421-14435, B1:14719-14721; ABS |
| `yoshi_was_slot` | `$4018E2` | 1 | `$7E18E2` | Last frame's `yoshi_slot` (`YoshiIsLoose`): the sprite loop copies it and clears `yoshi_slot` before the sprites run, so sprites read this one | R:1906 (`YoshiIsLoose`); B1:119-121; ABS |
| `riding_yoshi` | `$40187A` | 1 | `$7E187A` | Non-zero while riding Yoshi | R:1842 (`PlayerRidingYoshi`); B3:6962-6965; C:666; ABS |
| `star_kill_count` | `$4018D2` | 1 | `$7E18D2` | Star-kill combo counter (capped at 8; picks score and sound) | R:1889 (`StarKillCounter`); B1:5438-5445; C:705; ABS |
| `carry_yoshi` | `$400DC1` | 1 | `$7E0DC1` | Non-zero: Mario brings Yoshi into the next level. Every level load spawns the carried Yoshi under Mario and raises Mario 16 px (`CODE_02A751` -> `CODE_00FC7A`); the level's own Yoshi then removes itself (`InitYoshi`). Entering a level from a map tile sets it from `saved_player_yoshi`; tests write it with `yoshi_color` (`rf.smw.enter_level` `opts.yoshi`) | R:1378 (`CarryYoshiThruLvls`); `bank_04.asm:1806-1809`; `bank_05.asm:72`; `bank_02.asm:5164-5177`; B0:14372-14412; B1:586-592; ABS |
| `yoshi_color` | `$4013C7` | 1 | `$7E13C7` | Yoshi's OBJ attribute (palette): `$04` yellow, `$06` blue, `$08` red, `$0A` green (sprite `$35`'s `$166E` tweaker is `$2A`, palette nibble `$0A`) | R:1450 (`YoshiColor`); B1:14487-14488 (from the ridden Yoshi); B0:14406-14407 (spawn); vanilla byte `$07F433`; ABS |
| `yoshi_slot` | `$4018DF` | 1 | `$7E18DF` | Yoshi's sprite slot + 1 while he is in the level (0 = none) | R:1903 (`CurrentYoshiSlot`); B1:14536-14538; ABS |
| `yoshi_wings` | `$40141E` | 1 | `$7E141E` | 2 while Yoshi holds a wing shell (or in the Yoshi heaven bonus): the player code takes the wing physics (`CODE_00D8CD`). Yoshi clears it each frame before setting it again, so the player code sees last frame's value | R:1539 (`YoshiHasWingsEvt`); B1:14525-14527, B1:15218-15258; B0:10393-10397; ABS |
| `cape_image` | `$4013DF` | 1 | `$7E13DF` | Cape image (`PlayerCapePose`): the pose routine steps it whenever `cape_ani_timer` is 0, through 3..6 while rising or walking and 5..10 while falling; spin images from `DATA_00CEA9` | R:1474; B0:9094-9159, B0:9174-9175; ABS |
| `cape_ani_timer` | `$4014A2` | 1 | `$7E14A2` | Frames until the next cape image step | R:1653 (`CapeAniTimer`); B0:9095-9096, B0:9154-9159; ABS |
| `cape_pump_timer` | `$4014A4` | 1 | `$7E14A4` | Flight: frames between flight-phase steps (8, or 2 at a full dive) | R:1655 (`CapePumpTimer`); B0:10273-10290; ABS |
| `cape_float_timer` | `$4014A5` | 1 | `$7E14A5` | Cape float: set to 16 when 0 and B is held in the air; while non-zero or B held, a fall of `$10` or faster is clamped to `$10` with no gravity (a caped rider on a wingless Yoshi too) | R:1656 (`CapeFloatTimer`); B0:10389-10438; ABS |
| `cape_spin_timer` | `$4014A6` | 1 | `$7E14A6` | `$12` on a cape spin (Y/X newly pressed; not ducking, on Yoshi or spin jumping); no vertical effect | R:1657 (`CapeSpinTimer`); B0:9341-9354; ABS |
| `takeoff_timer` | `$40149F` | 1 | `$7E149F` | Cape takeoff: `$50` after a P-speed jump; with `player_in_air` = `$0C` and the timer > 1 a held B keeps `$7D` at -56 (`DATA_00D7B9`); `CODE_00D8E7` holds it at 1-2 while `$72` = `$0C`; flight can start only while it is non-zero | R:1650 (`TakeoffTimer`); B0:9984-9993, B0:10231-10232, B0:10408-10414; ABS |
| `run_takeoff_timer` | `$4014A0` | 1 | `$7E14A0` | Non-zero: the air pose skips the jump/fall pose (`RunTakeoffTimer`) | R:1651; B0:9233-9234; ABS |
| `next_flight_phase` | `$401408` | 1 | `$7E1408` | Flight: the glide step the d-pad asks for, relative to facing | R:1518 (`NextFlightPhase`); B0:10248-10292; ABS |
| `max_stage_of_flight` | `$401409` | 1 | `$7E1409` | Flight: the stored dive speed, turned into a climb on a pull-up | R:1519 (`MaxStageOfFlight`); B0:10239, B0:10310-10322, B0:10487-10499; ABS |

## Sound ports (mirrors written by game code, sent to the SPC by AddmusicK)

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `sfx_1df9` | `$401DF9` | 1 | `$7E1DF9` | Sound effect, bank 1 | R:2030 (`SPCIO0`); C:826; AMK `patch.asm:95`; ABS |
| `music` | `$401DFB` | 1 | `$7E1DFB` | Music | R:2032 (`SPCIO2`); C:828; AMK `patch.asm:97`; ABS |
| `sfx_1dfc` | `$401DFC` | 1 | `$7E1DFC` | Sound effect, bank 3 | R:2033 (`SPCIO3`); C:829; AMK `patch.asm:98`; ABS |

## Sprite tables (vanilla 12 slots, SA-1 22 slots)

Read slot `i` at `base + i`. On SA-1 the tables are relocated individually (not by the DP/ABS rule); always use
the tools' defines (`!14C8`, `!sprite_status`, ...), never a hand-written address. Bytes = 22, the SA-1 slots
(was 12: SMW-071), so `rf.read("spr_status", 21)` works.

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `spr_num` | `$003200` | 22 | `$7E009E` | Sprite number | R:916-919 (`SpriteNumber`); C:147; SD:356 / SD:409; SR:94 |
| `spr_y_speed` | `$00309E` | 22 | `$7E00AA` | Y speed (DP `$9E` on SA-1) | R:921-924 (`SpriteYSpeed`); C:148; SD:357 / SD:410; SR:63 |
| `spr_x_speed` | `$0030B6` | 22 | `$7E00B6` | X speed | R:926-929 (`SpriteXSpeed`); C:149; SD:358 / SD:411; SR:69 |
| `spr_c2` | `$0030D8` | 22 | `$7E00C2` | Misc table (DP `$D8` on SA-1) | R:931-934 (`SpriteTableC2`); C:150; SD:359 / SD:412; SR:75 |
| `spr_y_lo` | `$003216` | 22 | `$7E00D8` | Y position, low byte | R:956-960 (`SpriteYPosLow`); C:155; SD:360 / SD:413 |
| `spr_x_lo` | `$00322C` | 22 | `$7E00E4` | X position, low byte | R:962-966 (`SpriteXPosLow`); C:156; SD:361 / SD:414 |
| `spr_status` | `$003242` | 22 | `$7E14C8` | Status: 0 empty, 1 init, 2 killed falling, 3 smushed, 4 spin-jumped, 6 goal coin, 8 normal, 9 stunned, `$0A` kicked, `$0B` carried | R:1703 (`SpriteStatus`); B1:190-202 (status dispatch); C:536; SD:362 / SD:415; SR:112 |
| `spr_y_hi` | `$003258` | 22 | `$7E14D4` | Y position, high byte | R:1704 (`SpriteYPosHigh`); C:537; SD:363 / SD:416 |
| `spr_x_hi` | `$00326E` | 22 | `$7E14E0` | X position, high byte | R:1705 (`SpriteXPosHigh`); C:538; SD:364 / SD:417 |
| `spr_151c` | `$003284` | 22 | `$7E151C` | Misc table (eggs: delay in trail samples) | R:1710 (`SpriteMisc151C`); SD:419 |
| `spr_1528` | `$00329A` | 22 | `$7E1528` | Misc table (eggs: colour) | R:1711 (`SpriteMisc1528`); SD:420 |
| `spr_1540` | `$0032C6` | 22 | `$7E1540` | Decrementing timer (CODE_0180D2 counts it down every unlocked frame) | R:1713 (`SpriteMisc1540`); B1:143-166; SD:425 |
| `spr_154c` | `$0032DC` | 22 | `$7E154C` | Decrementing timer; vanilla sets 8 after Mario contact to block repeat hits | R:1714 (`SpriteMisc154C`); B1:5463-5468; C:547; SD:373 / SD:426 |
| `spr_1570` | `$00331E` | 22 | `$7E1570` | Misc table (eggs: ricochets) | R:1717 (`SpriteMisc1570`); SD:429 |
| `spr_157c` | `$003334` | 22 | `$7E157C` | Facing: 0 right, 1 left (Yoshi: `PlayerDirection` = this EOR 1, B1:14489-14491) | R:1718 (`SpriteMisc157C`); SD:430 |
| `spr_blocked` | `$00334A` | 22 | `$7E1588` | Blocked sides from the object routine `CODE_019140`: bit 0 right, 1 left, 2 down, 3 up | R:1719 (`SpriteBlockedDirs`); B1:2433-2436; B3:2041-2054; SD:431 |
| `spr_1594` | `$003360` | 22 | `$7E1594` | Misc table (eggs: line position; Yoshi: tongue state) | R:1720 (`SpriteMisc1594`); B1:15151-15157; SD:432 |
| `spr_oam_index` | `$0033A2` | 22 | `$7E15EA` | OAM index into `$0300` for this sprite | R:1730 (`SpriteOAMIndex`); C:561; SD:386 / SD:439 |
| `spr_1602` | `$0033CE` | 22 | `$7E1602` | Animation frame. Yoshi: the ridden frame (walk 0-2 from `YoshiWalkFrames`, 2 falling, 5 rising, 3 turning, 4 ducking), turned into head and body tiles by `CODE_01EF18` | R:1732 (`SpriteMisc1602`); SD:388 / SD:441; B1:14398-14456, B1:14933-14998 |
| `spr_tweak_1656` | `$4015D0` | 22 | `$7E1656` | Tweaker 1 (object clipping, stomp behaviour) | R:1739 (`SpriteTweakerA`); C:570; SD:395 / SD:448 (`$75D0`) |
| `spr_tweak_1662` | `$4015EA` | 22 | `$7E1662` | Tweaker 2: bits 0-5 = sprite clipping index used by GetSpriteClippingA/B | R:1740 (`SpriteTweakerB`); B3:6985-6987; C:571; SD:396 / SD:449 (`$75EA`) |
| `spr_tweak_166e` | `$401600` | 22 | `$7E166E` | Tweaker 3 | R:1741 (`SpriteTweakerC`); C:572; SD:397 / SD:450 (`$7600`) |
| `spr_tweak_167a` | `$401616` | 22 | `$7E167A` | Tweaker 4. Bit `$80` = no default Mario interaction; **bit `$02` = immune to star** (the vanilla star kill skips it); bit `$20` = interact every frame | R:1742 (`SpriteTweakerD`); B1:5386-5388, B1:5424-5425, B1:5433-5437 (SMWDisX's comment on 5435 says "process interaction every frame"; the code tests `AND #$02` = star immunity); C:573; SD:398 / SD:451 (`$7616`) |
| `spr_tweak_1686` | `$40162C` | 22 | `$7E1686` | Tweaker 5 | R:1743 (`SpriteTweakerE`); C:574; SD:399 / SD:452 (`$762C`) |
| `spr_load_status` | `$418A00` | 128 | `$7E1938` | Per-level sprite load flags (SA-1: 255 entries) | R:1968 (`SpriteLoadStatus`); C:764; MM:216-217; SD:403 |
| `pixi_extra_bits` | `$400040` | 22 | `$7FAB10` | PIXI: extra bits of the sprite (`$04` = extra bit set); WRAM address is PIXI on a non-SA-1 ROM | SD:173, SD:187 (`$6040` on SA-1); BW:41-42 (`$40:0000-$00FF` = sprite tool tables) |
| `pixi_extra_prop_1` | `$400057` | 22 | `$7FAB28` | PIXI: extra property byte 1 from the sprite's `.json` (the Screw marker candidate) | SD:175, SD:189 (`$6057`) |
| `pixi_extra_prop_2` | `$40006D` | 22 | `$7FAB34` | PIXI: extra property byte 2 | SD:176, SD:190 (`$606D`) |
| `pixi_sprite_num` | `$400083` | 22 | `$7FAB9E` | PIXI: custom sprite number | SD:177, SD:191 (`$6083`) |
| `minext_num` | `$4017F0` | 12 | `$7E17F0` | Minor extended sprite number per slot (0 free; 3 = an egg-shell piece, `CODE_028E7E`) | R:1813 (`MinExtSpriteNumber`); `bank_02.asm` CODE_028B94 pointer table; SD:249 (`$77F0` on SA-1); ABS |
| `minext_y_lo` | `$4017FC` | 12 | `$7E17FC` | Minor extended sprite Y, low byte, per slot | R:1814 (`MinExtSpriteYPosLow`); SD:250; ABS |
| `minext_x_lo` | `$401808` | 12 | `$7E1808` | Minor extended sprite X, low byte, per slot | R:1815 (`MinExtSpriteXPosLow`); SD:252; ABS |
| `minext_timer` | `$401850` | 12 | `$7E1850` | Minor extended sprite frames left per slot (the star sparkle `$05`: big, then a sparkle, then a dot) | R:1821 (`MinExtSpriteTimer`); SD:258; `bank_02.asm:1907-1954` (`CODE_028ED2`); ABS |
| `ext_spr_num` | `$40170B` | 10 | `$7E170B` | Extended sprite number per slot (0 = free; `$10` = spin-jump star, 4 spawned by `$07FC3B`) | R:1777 (`ExtSpriteNumber`); B7:1290-1305 (`CODE_07FC3B`); C:606; SD:229 (`$770B` on SA-1); ABS |
| `ext_spr_y_lo` | `$401715` | 10 | `$7E1715` | Extended sprite Y, low byte of its level position, per slot | R:1778 (`ExtSpriteYPosLow`); SD:230; ABS |
| `ext_spr_x_lo` | `$40171F` | 10 | `$7E171F` | Extended sprite X, low byte of its level position, per slot | R:1779 (`ExtSpriteXPosLow`); SD:231; ABS |
| `ext_spr_x_speed` | `$401747` | 10 | `$7E1747` | Extended sprite X speed per slot (1/16 px a frame, signed; `$0F` "Yoshi stomp" dust: `$18` / `$E8`, `bank_02.asm:3647-3654`) | R:1783 (`ExtSpriteXSpeed`); SD:235; ABS |
| `coin_spr_num` | `$4017D0` | 4 | `$7E17D0` | Spinning coin sprite per slot (the coin out of a ? block; 0 = free, 1 = vanilla's: PIXI makes 2+ custom), rises at `$D0` from 16 px over its spawn | R:1805 (`CoinSpriteExists`); `bank_02.asm:1319-1349` (`CODE_028A66`); SD:276 (`spinning_coin_num`); pixi `asm/spinningcoin.asm` `Fix`; ABS |
| `smoke_num` | `$4017C0` | 4 | `$7E17C0` | Smoke sprite per slot (0 free, 1 = the puff of smoke, 5 = glitter); Y low byte at `$17C4`, X low byte at `$17C8`, frames left at `$17CC` (the puff: `$1B`) | R:1801-1804 (`SmokeSpriteNumber`, `SmokeSpriteYPos`, `SmokeSpriteXPos`, `SmokeSpriteTimer`); `bank_02.asm:1298-1317` (`CODE_028A44`); SD:265-268; ABS |
| `smoke_y` | `$4017C4` | 4 | `$7E17C4` | Smoke sprite Y per slot, the low byte of its level position (drawn against the camera) | R:1802 (`SmokeSpriteYPos`); ABS |
| `smoke_x` | `$4017C8` | 4 | `$7E17C8` | Smoke sprite X per slot, the low byte of its level position | R:1803 (`SmokeSpriteXPos`); ABS |

## OAM mirror

The SA-1 build moves the mirror with the ABS rule. Checked in the spike ROM (`packs/smw/build/spike/smw_sa1.sfc`,
first 512 KiB): every vanilla `STA $0302,Y` (167), `STA $0202,Y` (51), `STA $0300,Y` (124), `STA $0460,Y` (50)
became `STA $6302/$6202/$6300/$6460,Y`, none left. SA-1 Pack 1.40 **MaxTile** rebuilds `$0200-$03FF` from four
priority buffers at the end of each frame (`docs/maxtile.html:62-100`), so new tiles should come from the MaxTile
API (`JSL $0084B0`, maxtile.html:203-244), not from hand-picked slots. Details: SITES.md.

| Name | SA-1 (read by tests) | Bytes | Vanilla | Meaning | Source |
|---|---|---|---|---|---|
| `oam` | `$400200` | 512 | `$7E0200` | OAM table 1 mirror: 128 x (X, Y, tile, `yxppccct`). `$0200-$02FC` = special tiles (extended, cluster...) | R:1059-1090 (`OAMMirror`); C:172; maxtile.html:84; ABS |
| `oam_sprites` | `$400300` | 256 | `$7E0300` | Second half of table 1: player/Yoshi (`$0300-$032C` under MaxTile) and normal sprites (index from `$15EA`) | B1:2052-2076, B0:11488, B0:11513 (`STA OAMTile*+$100,Y`); maxtile.html:86, :100; ABS |
| `oam_hi` | `$400400` | 32 | `$7E0400` | OAM table 2 mirror (X bit 8 + size), packed | R:1094-1098 (`OAMTileBitSize`); ABS |
| `oam_size` | `$400420` | 128 | `$7E0420` | One byte per OAM slot: `------sx` (size, X bit 8); packed into `$0400` by ConsolidateOAM | R:1100-1107 (`OAMTileSize`); C:174; ABS |

## Free RAM

The Screw hack's code runs on **both CPUs** on the SA-1 base: UberASM gamemode code runs on the S-CPU
(`UberASMTool21/asm/base/main.asm:77-78` hooks `$009322`, which the S-CPU executes), while sprites (PIXI) and
player/block interaction (GPS) run on the SA-1 (`SA1-Pack-140/boost/sprites.asm:72-74,524-532`,
`boost/level_mode.asm:13-15,126-142`). The SA-1 cannot reach WRAM (MM:112), so shared state
**must** live in I-RAM or BW-RAM.

**Chosen for `!screw` (7 bytes): I-RAM `$3500-$3506`** (S-CPU bus `$003500`). Why: IR:337-338 documents
`$3500-$35FF` as "Empty. Cleared on reset." (SA-1 Pack clears it only at reset: `SA1-Pack-140/sa1.asm:255-260`,
MVN over `$3200-$36FF`); it is the fastest RAM for both CPUs (IR:12); no installed tool references `$35xx`
(grep of `.tools/smw/{SA1-Pack-140,pixi_v1.43,UberASMTool21,gps144,AddmusicK.1.0.11}` `*.asm`, 2026-12-11); a
byte-pattern scan of the spike ROM's code areas found no absolute access to `$3500-$35FF` (the few matches are
compressed data). Not cleared on level load, so the hack clears it itself (the handoff already resets on level
entry and death). The hack's `RAM.md` gets the row; it cannot be machine-read by rf.lua until rf.lua reads SA-1
addresses (caveat above).

Other free RAM (leads, not permission: claim a block in the hack's `RAM.md` with its own citation):

| Range | Size | Reach | Cleared | Notes | Source |
|---|---|---|---|---|---|
| I-RAM `$3507-$35FF` | 249 | both CPUs | reset | rest of the `!screw` page | IR:337-338 |
| I-RAM `$3600-$36FF` | 256 | both CPUs | reset | | IR:355-356; `sa1.asm:255-260` |
| I-RAM `$3140-$317E` | 63 | both CPUs | reset | `$3100-$313F` next to it is SA-1 scratch | IR:50-56 |
| BW-RAM `$41:8AFF-$41:9FFF` | 5377 | both CPUs | **never** (battery-backed) | init it yourself | BW:197-198 |
| BW-RAM `$40:4000-$40:AFFF` | 28672 | both CPUs | never (battery-backed) | slow-ish (5.37 MHz) | BW:130-131 |
| WRAM `$7E:0010-$7E:0FFF` | 4080 | **S-CPU only** | no | UberASM/NMI-only state; SA-1 code cannot see it | WR:35-37 |
| vanilla `$0060-$0063` | 4 | both (SA-1 `$3060`) | yes (ClearMemory) | unused in vanilla | R:507-510 |
| vanilla `$00F0-$00FE` | 15 | both (SA-1 `$30F0`) | yes | `$00FF` excluded: SA-1 Pack writes `$30FF` as the MVP fill byte (`sa1.asm:190`) | R:968-971 |
| vanilla `$0DC3-$0DC6` | 4 | both (SA-1 `$400DC3`) | yes | | R:1380-1381 |
| vanilla `$0F3A-$0F3F`, `$0F42-$0F47` | 6 + 6 | both (SA-1 `$400F3A`) | yes | | R:1424-1428 |
| vanilla `$146C-$146F`, `$1487-$148A` | 4 + 4 | both (SA-1 `$40146C`) | yes | | R:1599-1600, R:1630-1631 |
| vanilla `$18C5-$18CC` | 8 | both (SA-1 `$4018C5`) | yes | | R:1885-1886 |

Taken (do not use): I-RAM `$3426-$34FF` (IR:319-320 says empty, but PIXI's More Extended Sprites tables live
there: SD:229-246); `$3100-$313F`, `$317F-$31FF` (SA-1 Pack: IR:50-126); `$40:0000-$40:00FF` (PIXI tables, BW:41-42);
`$40:010B-$40:010C` (level number, BW:51); `$40:010D-$40:01FF` (SA-1 Pack + MaxTile, BW:56-96); `$40:B000-$40:BFFF`
(MaxTile, BW:135); `$41:0000-$41:89FF` (SA-1 buffers, DSX, Wiggler, BW:164-189); `$41:A000-$41:C7FF` (SRAM expansion + SMW save area, BW:215-235);
WRAM `$7E1D00-$7E1FFF` (IRQ code, SA-1 call stubs, S-CPU stack: WR:46-114); `$7FAC80-$7FAC81` (UberASM `freeram:`,
`UberASMTool21/list.txt:23`); `$7FB000+` (AddmusicK `!FreeRAM`, `asm/SNES/patch.asm:40` and its use list `:60-69`).

## Handoff corrections (Screw Loose handoff, 2026-12-11)

Every address the handoff names was checked against this map. The addresses and their vanilla meanings are
right, including the three clipping routines (`$03B664` GetMarioClipping, `$03B69F` GetSpriteClippingA,
`$03B72B` CheckForContact: B3:6947-7083, entry bytes identical in vanilla and the spike SA-1 ROM; details in
SITES.md), `$18 & #$10` = newly pressed R, and `$167A & #$02` = star-immune. Two plans **do not work as written**
and one needs the SA-1 numbers:

1. **WRONG: hitstop through `$9D` alone does nothing in most levels.** The handoff sets `$9D` = 1 in gamemode
   `main:`. Later in the same frame the normal player state calls `CODE_00CDDD` (B0:8846-8851), which in every
   level with horizontal scrolling (`$1411` ≠ 0) does `$9D = $13FD` (B0:8998-9003), i.e. 0. That runs before
   the sprites (B0:4533-4534), so nothing freezes. Vanilla's own freeze (the keyhole) sets **`$13FB` and
   `$9D`** together (B0:7845-7846); with `$13FB` set the player routine is skipped (B0:7898-7900) and `$9D` stays.
   Writing `$13FB` is a fourth vanilla touch, so per the handoff's rule it goes to Open questions / the human
   before code. Also: clearing `$9D` when hitstop ends must not clear a freeze vanilla set meanwhile (power-up
   animation, death); restore what was there, or only clear while `$71` = 0.
2. **WRONG: sprite slots are 0-21 on our base, not 0-11.** SA-1 Pack's More Sprites gives 22 slots (SD:95,
   `uber_defines.asm:20`, `gps144/defines.asm:25`). Loop `!sprite_slots-1` down to 0 and use the tools' table
   defines (`!14C8`, `!AA`, `!167A`, ...): on SA-1 the Y speed table `$AA` is DP `$9E`, `$C2` is `$D8`, `$167A` is
   `$7616` (see "Sprite tables").
3. **Pose timing.** Forcing `$13E0` in gamemode `main:` is overwritten the same frame: the player code rewrites
   the pose (B0:9315 and others) after `DrawMarioAndYoshi` already drew the old one (B0:4531 then B0:4533). Write
   it in gamemode `end:` (runs after vanilla, `UberASMTool21/asm/base/gamemode.asm:56-59`); it shows next frame.
4. **OAM on SA-1.** "OAM slots reserved for the ring" does not hold on SA-1 Pack 1.40: MaxTile clears and
   rebuilds `$0200-$03FF` each frame (`docs/maxtile.html:62-100`). Allocate the ring's tiles with the MaxTile API
   (`JSL $0084B0`, maxtile.html:203-244) from code that runs after the OAM clear (UberASM level `main:` calls it at
   `$00A242`, `level.asm:64-71`).
5. **Clarifications, not errors.** `$18D2` is the *star-kill* combo (B1:5438-5445); the stomp combo is `$1697`;
   leave both alone. `$148F` is one of two carry flags (`$1470` is the other). `$7B`/`$7D` are the high bytes of
   4.12 speeds at `$7A`/`$7C`. `$13BF` is used as one byte. SMWDisX's `rammap.asm` comments for `$15-$18` are
   swapped (the handoff has them right). Clearing bit `$10` of `$17`/`$18` in gamemode `main:` does stop R
   scrolling: the scroll reads only `$17` (B0:9011-9019) and the NMI rebuilds the bytes every frame (B0:293).
   UberASM gamemode `main:` does run before the vanilla mode code (`gamemode.asm:23-54`), on the S-CPU, while
   sprites and GPS blocks run on the SA-1, hence `!screw` in I-RAM. Sounds: the pack already uses AddmusicK
   (`pack.toml [[tool]] addmusick`).
