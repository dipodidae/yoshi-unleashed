-- packs/smw/lua/smw.lua : SMW helpers for cold-boot Lua tests and renders (reach it as rf.smw).
--
--   local rf = require("rf")
--   rf.test("my level", function()
--     rf.smw.enter_level(0x105)                -- power-on -> title -> level 105, Mario in control
--     ...
--   end)
--
-- How enter_level works (no ROM patch, no savestate): it waits for the title screen (game mode 7, which runs
-- the attract-demo level through GM14Level: SMWDisX bank_00.asm:3346-3378), then does what a vanilla pipe exit
-- does (bank_00.asm:9632-9634: INC SublevelCount, GameMode = $0F) with every screen exit pointing at level N.
-- The level loader then takes the "sublevel" path and reads the exit table at Mario's screen
-- (bank_05.asm:7092-7102, CODE_05D796; Lunar Magic hijacks it to add the high bit and secondary exits).
-- Exit format = the community Teleport routine shipped with UberASMTool 2.1 / GPS 1.4.4
-- (.tools/smw/UberASMTool21/routines/Teleport.asm:27-30): $19B8,x = level low byte, $19D8,x = high bit | $04.
-- All RAM goes through packs/smw/RAM.md names (SA-1 addresses).
local rf = require("rf")
local smw = {}

smw.GM_TITLE, smw.GM_FADE_TO_LEVEL, smw.GM_LEVEL = 7, 0x0F, 0x14   -- SMWDisX rammap.asm:989-1002
smw.GM_FADE_TO_OVERWORLD, smw.GM_OVERWORLD = 0x0B, 0x0E           -- rammap.asm:996, :999
local TIMER_TABLE = { [0] = 0, 2, 3, 4 }                         -- TimerTable, bank_05.asm:511-512
local LAYER1_PTRS = 0x05E000                                      -- Layer1Ptrs, SMW_U.sym:9450

local BUS = emu.memType.snesMemory
local function rd(a) return emu.read(a, BUS, false) end
local function rd24(a) return rd(a) | rd(a + 1) << 8 | rd(a + 2) << 16 end

local function wait_for(cond, limit, what)
  local n = 0
  while not cond() do
    rf.wait(1)
    n = n + 1
    if n > limit then error({ rf_fail = what .. " not reached within " .. limit .. " frames (game_mode=" .. rf.read("game_mode") .. ")" }) end
  end
  return n
end

-- Primary-header timer (hundreds digit) of level n, read from the ROM like bank_05.asm:600-614 does:
-- 4th header byte of the Layer 1 data, bits 6-7, through TimerTable.
function smw.header_timer(n)
  local p = rd24(LAYER1_PTRS + 3 * n)
  return TIMER_TABLE[(rd(p + 3) >> 6) & 3]
end

-- Power-on -> level n (0x000-0x1FF). opts:
--   secondary = true   n is a secondary entrance number (Lunar Magic exit flag bit 1, see SMW-025)
--   powerup = 0..3, lives = n (default 4), timer = hundreds digit (default: the level header's, as the
--   overworld entry would set it; the sublevel path skips it: bank_05.asm:609-614)
--   yoshi = colour     start on Yoshi (`yoshi_color`: $04 yellow, $06 blue, $08 red, $0A green), as entering from a
--   map tile does (OWPU_EnterLevel, bank_04.asm:1806-1809, which this path skips)
--   settle = frames to wait after the level starts (default 30)
-- Returns the number of frames it took. Fails the test if the game does not reach the level.
function smw.enter_level(n, opts)
  opts = opts or {}
  local t = wait_for(function() return rf.read("game_mode") == smw.GM_TITLE end, 1200, "title screen")
  -- Via the overworld load first, as a real game does (file select -> GM0B -> GM0C): GM0C runs SetUpScreen and
  -- uploads the overworld GFX, so the level load re-uploads every FG/BG GFX file. Straight from the title, Lunar
  -- Magic's loader skipped the files it thought were still in VRAM, and a hack whose title replaces VRAM showed
  -- its title tiles as level BG/FG (screwloose: vertical stripes, pink blocks; notes/inbox/2026-12-12-title-stale-level-gfx.md).
  rf.write("overworld_override", 0)            -- the title set it to the title level (bank_00.asm:2621-2630): GM0C would load it
  rf.write("game_mode", smw.GM_FADE_TO_OVERWORLD)
  t = t + wait_for(function() return rf.read("game_mode") == smw.GM_OVERWORLD end, 600, "game mode $0E (overworld)")
  rf.write("sublevel_count", 1)
  for i = 0, 31 do
    rf.write("exit_table_lo", n & 0xFF, i)
    rf.write("exit_table_hi", ((n >> 8) & 1) | 0x04 | (opts.secondary and 0x02 or 0), i)
  end
  if opts.yoshi then                           -- the level load spawns a carried Yoshi under Mario and increments
    rf.write("carry_yoshi", 1)                 -- riding_yoshi (bank_05.asm:72 -> CODE_02A751 -> CODE_00FC7A,
    rf.write("yoshi_color", opts.yoshi)        -- bank_02.asm:5164-5177, bank_00.asm:14372-14412)
    rf.write("riding_yoshi", 0)
  end
  rf.write("game_mode", smw.GM_FADE_TO_LEVEL)
  t = t + wait_for(function() return rf.read("game_mode") == smw.GM_LEVEL end, 600, "game mode $14 (level)")
  if not opts.secondary then
    rf.assert_eq(rf.read("uber_level"), n, "enter_level: loaded level")
  end
  rf.write("timer_hundreds", opts.timer or smw.header_timer(n))
  rf.write("player_lives", (opts.lives or 4) - 1)   -- the status bar shows lives + 1
  if opts.powerup then rf.write("powerup", opts.powerup) end
  rf.wait(opts.settle or 30)
  return t + (opts.settle or 30)
end

-- From inside a level -> level n through a sublevel exit, as a pipe or door does (bank_00.asm:9632-9634:
-- INC SublevelCount, GameMode = $0F), with every screen exit pointing at n. No overworld in between, so nothing
-- reloads what the level loader thinks is still in VRAM. Same opts as enter_level (secondary, settle).
function smw.warp(n, opts)
  opts = opts or {}
  rf.assert_eq(rf.read("game_mode"), smw.GM_LEVEL, "warp: starts in a level")
  for i = 0, 31 do
    rf.write("exit_table_lo", n & 0xFF, i)
    rf.write("exit_table_hi", ((n >> 8) & 1) | 0x04 | (opts.secondary and 0x02 or 0), i)
  end
  rf.write("sublevel_count", (rf.read("sublevel_count") + 1) & 0xFF)
  rf.write("game_mode", smw.GM_FADE_TO_LEVEL)
  wait_for(function() return rf.read("game_mode") ~= smw.GM_LEVEL end, 60, "warp: level left")
  local t = wait_for(function() return rf.read("game_mode") == smw.GM_LEVEL end, 600, "game mode $14 (level)")
  if not opts.secondary then rf.assert_eq(rf.read("uber_level"), n, "warp: loaded level") end
  rf.wait(opts.settle or 30)
  return t + (opts.settle or 30)
end

-- From the title or a level -> overworld -> the level at the player's overworld position, entered as the map does:
-- SublevelCount = 0, so GM10 shows "MARIO START!" (bank_00.asm:2596-2611) and its letters overwrite OBJ tiles
-- $00-$05 $10-$15 $4A-$4F $5A-$5F (CODE_00A7C2, :5119-5155). We clear Yoshi's House's tile ($56), which skips the
-- text. The level number comes from the overworld position (CODE_05D83E, bank_05.asm), so read `uber_level`.
-- Returns the frames it took and whether the text was loaded (`upload_mario_start` seen set).
function smw.enter_from_overworld(opts)
  opts = opts or {}
  if rf.read("game_mode") ~= smw.GM_LEVEL then
    wait_for(function() return rf.read("game_mode") == smw.GM_TITLE end, 1200, "title screen")
  end
  rf.write("overworld_override", 0)            -- set: no text and the override's level (bank_05.asm CODE_05D83E)
  rf.write("game_mode", smw.GM_FADE_TO_OVERWORLD)
  local t = wait_for(function() return rf.read("game_mode") == smw.GM_OVERWORLD end, 600, "game mode $0E (overworld)")
  rf.write("sublevel_count", 0)
  rf.write("overworld_layer1_tile", 0)
  rf.write("game_mode", smw.GM_FADE_TO_LEVEL)
  local text = false
  t = t + wait_for(function()
    if rf.read("upload_mario_start") ~= 0 then text = true end
    return rf.read("game_mode") == smw.GM_LEVEL
  end, 900, "game mode $14 (level)")
  rf.wait(opts.settle or 30)
  return t + (opts.settle or 30), text
end

return smw
