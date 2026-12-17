-- packs/smw/lua/render.lua : MesenCE script behind `./rf level render` (packs/smw/levellab/render.py).
-- Env: RF_LEVEL (hex level number), RF_OUT (output folder), optional RF_STEP (camera px/frame, default 8),
-- RF_NO_SHOTS=1 (skip the pictures: tile buffer and entrances only, for `./rf level reach`),
-- RF_ENTRANCES (comma list of hex secondary entrance numbers to locate: entrances.txt "id level x y").
-- Output in RF_OUT: shot_NNN.png (256x224 emulator screenshots), shots.txt ("NNN x y" = camera of each shot),
-- info.txt (key value), map16_lo.bin / map16_hi.bin (level tile buffer), screens.bin (LM screen pointers).
--
-- Method (RAM names: packs/smw/RAM.md):
--  1. rf.smw.enter_level(N) from power-on.
--  2. Record Mario's position (the entrance), then freeze like the keyhole does (sprite_lock + player_frozen,
--     SMWDisX bank_00.asm:7845-7846) and hide Mario (player_hidden = $FF). The status bar (BG3) is hidden by
--     render.py with MesenCE's --snes.hideBgLayer3 (the game sets TM only at level load: bank_05.asm:144).
--  3. Drive the camera through next_layer1_x/y: with the horizontal and vertical scroll settings at 0,
--     UpdateScreenPosition just copies them into layer1_x/y (bank_00.asm:13650-13653, 13663-13665, 13783-13786).
--     Layer 2 is set to follow layer 1 1:1 (horiz/vert_layer2_setting = 1, bank_00.asm:13733-13756) so the
--     background stitches without parallax seams, like Lunar Magic's editor view. The level's own tile streamer then uploads one 16-px column/row per frame at the
--     edge named by layer1_scroll_dir (bank_05.asm:811-835, CODE_0586F1), and the sprite loader spawns sprites at
--     that edge every other frame (bank_02.asm:5223-5227): so the camera moves at most 8 px per frame.
--  4. At each capture point: hold 4 frames, screenshot, record the camera RAM really used.
--  5. Secondary entrances: restore a snapshot taken on the title screen, enter through each one
--     (enter_level secondary = true) and record where Mario appears: measured, not computed from LM's formats.
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local LEVEL = tonumber(os.getenv("RF_LEVEL") or "105", 16)
local STEP = tonumber(os.getenv("RF_STEP") or "8")
local VIEW_W, VIEW_H = 256, 224
local BUS = emu.memType.snesMemory

local function write_file(path, data)
  local f = assert(io.open(path, "wb")); f:write(data); f:close()
end

local function dump(name, path)
  local e = rf.ram[name]
  local buf = {}
  for i = 0, e.bytes - 1 do buf[#buf + 1] = string.char(emu.read(e.addr + i, e.mem, false)) end
  write_file(path, table.concat(buf))
end

local cam_x, cam_y = 0, 0

local function hold()           -- re-applied every frame: the game may rewrite any of these
  rf.write("sprite_lock", 1)
  rf.write("player_frozen", 1)
  rf.write("player_hidden", 0xFF)
  rf.write("horiz_scroll_setting", 0)
  rf.write("vert_scroll_setting", 0)
  rf.write("horiz_layer2_setting", 1)
  rf.write("vert_layer2_setting", 1)
  rf.write("next_layer1_x", cam_x)
  rf.write("next_layer1_y", cam_y)
end

local function step_to(x, y)
  while cam_x ~= x or cam_y ~= y do
    local dx = math.max(-STEP, math.min(STEP, x - cam_x))
    local dy = math.max(-STEP, math.min(STEP, y - cam_y))
    cam_x, cam_y = cam_x + dx, cam_y + dy
    local dir = (dx > 0 or (dx == 0 and dy > 0)) and 2 or 0
    rf.write("layer1_scroll_dir", dir)
    rf.write("layer2_scroll_dir", dir)
    hold()
    rf.wait(1)
  end
end

local shots = {}
local function capture()
  for _ = 1, 4 do hold(); rf.wait(1) end
  local n = #shots
  local name = string.format("shot_%03d", n)
  write_file(rf.OUT .. "/" .. name .. ".png", emu.takeScreenshot())
  shots[#shots + 1] = string.format("%03d %d %d", n, rf.read("layer1_x"), rf.read("layer1_y"))
end

local function stops(total, view, stride)
  local t, p = {}, 0
  if total <= view then return { 0 } end
  while p + view < total do t[#t + 1] = p; p = p + stride end
  t[#t + 1] = total - view
  return t
end

rf.test("render level " .. string.format("%03X", LEVEL), function()
  local t0 = os.clock()
  while rf.read("game_mode") ~= rf.smw.GM_TITLE do rf.wait(1) end
  local title = rf.snapshot()
  local frames = rf.smw.enter_level(LEVEL, { settle = 2 })
  local entrance_x, entrance_y = rf.read("player_x"), rf.read("player_y")
  local vertical = (rf.read("screen_mode") & 1) == 1
  local w, h
  if vertical then
    w, h = 2 * 256, rf.read("last_screen_v") * 256
  else
    w, h = rf.read("last_screen_h") * 256, rf.read("level_height")
  end
  cam_x, cam_y = rf.read("layer1_x"), rf.read("layer1_y")
  -- serpentine path: horizontal levels sweep rows of screens, vertical levels sweep columns
  local xs, ys = stops(w, VIEW_W, VIEW_W), stops(h, VIEW_H, VIEW_H)
  local path = {}
  if vertical then
    for i, x in ipairs(xs) do
      for j = 1, #ys do path[#path + 1] = { x, ys[i % 2 == 1 and j or #ys + 1 - j] } end
    end
  else
    for j, y in ipairs(ys) do
      for i = 1, #xs do path[#path + 1] = { xs[j % 2 == 1 and i or #xs + 1 - i], y } end
    end
  end
  if os.getenv("RF_NO_SHOTS") == "1" then path = {} end   -- `./rf level reach`: tile buffer only, no pictures
  for _, p in ipairs(path) do
    step_to(p[1], p[2])
    capture()
  end
  write_file(rf.OUT .. "/shots.txt", table.concat(shots, "\n") .. "\n")
  dump("map16_lo", rf.OUT .. "/map16_lo.bin")
  dump("map16_hi", rf.OUT .. "/map16_hi.bin")
  local sp = {}
  for _, n in ipairs({ "l1_screen_lo", "l1_screen_hi" }) do
    local e = rf.ram[n]
    for i = 0, e.bytes - 1 do sp[#sp + 1] = string.char(emu.read(e.addr + i, e.mem, false)) end
  end
  write_file(rf.OUT .. "/screens.bin", table.concat(sp))
  write_file(rf.OUT .. "/info.txt", table.concat({
    "level " .. LEVEL, "vertical " .. (vertical and 1 or 0), "width " .. w, "height " .. h,
    "level_height " .. rf.read("level_height"), "screen_mode " .. rf.read("screen_mode"),
    "last_screen_h " .. rf.read("last_screen_h"), "last_screen_v " .. rf.read("last_screen_v"),
    "uber_level " .. rf.read("uber_level"), "entrance_x " .. entrance_x, "entrance_y " .. entrance_y, "enter_frames " .. frames, "frames " .. rf.frame(),
    "cpu_seconds " .. string.format("%.2f", os.clock() - t0), "",
  }, "\n"))
  local ents = {}
  for id in (os.getenv("RF_ENTRANCES") or ""):gmatch("%x+") do
    rf.restore(title)
    rf.smw.enter_level(tonumber(id, 16), { secondary = true, settle = 1 })
    ents[#ents + 1] = string.format("%s %d %d %d", id, rf.read("uber_level"), rf.read("player_x"), rf.read("player_y"))
  end
  write_file(rf.OUT .. "/entrances.txt", table.concat(ents, "\n") .. "\n")
  rf.pass(#shots .. " shots, " .. #ents .. " entrances")
end)
