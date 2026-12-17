-- tests/lib/yoshitest.lua : Yoshi Unleashed tests: cold boot into a vanilla level on Yoshi, jump traces, and vanilla
-- physics on demand (the hooks' vanilla bytes written back into PRG-ROM, SMW-102).
--
--   package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
--   local rf = require("rf"); local yt = require("yoshitest")
--   yt.enter({ powerup = 2 })                        -- Yoshi's Island 1 on a green Yoshi, standing, in control
--   local tr = yt.jump(function(t) return true end)  -- stand jump, B held: tr.peak, tr.peak_f, tr.land, tr.v[t], tr.h[t]
local rf = require("rf")
local yt = {}

yt.LEVEL = 0x105          -- Yoshi's Island 1: flat ground at the start, where every jump test takes off
yt.GREEN = 0x0A           -- yoshi_color of a green Yoshi (packs/smw/RAM.md)

-- Hook sites (src/FREESPACE.md `hook` rows) with their bytes in the SA-1 base. `pc` is the offset in the headerless
-- 4 MiB ROM (sa1rom LoROM: bank * $8000 + address - $8000). Every new hook adds its row, so yt.vanilla_physics()
-- keeps measuring vanilla.
yt.HOOKS = {
  { pc = 0x0057E4, bytes = { 0xAC, 0x07, 0x74, 0xD0, 0x3B } },   -- $00D7E4 CODE_00D7E4 (src/hooks/flutter_physics.asm)
  { pc = 0x00AA33, bytes = { 0xA5, 0x74, 0xD0, 0x0A } },         -- $01AA33 BoostMarioSpeed (src/hooks/flutter_bounce.asm)
  { pc = 0x00F0D3, bytes = { 0xA9, 0x06, 0x8D, 0xF9, 0x7D } },   -- $01F0D3 the gulp (src/hooks/egg_swallow.asm)
  { pc = 0x00F34F, bytes = { 0xB9, 0x2C, 0x76, 0x29, 0x02, 0xF0, 0x1D } },   -- $01F34F the mouth test (src/hooks/egg_mouth.asm)
  { pc = 0x00F125, bytes = { 0x8D, 0xDA, 0x78, 0xA0, 0x20, 0x8C, 0xDE, 0x78 } },   -- $01F125 the berry egg (src/hooks/egg_berry.asm)
  { pc = 0x00A928, bytes = { 0xA9, 0xF8, 0x85, 0x7D } },         -- $01A928 the stomp kill's bounce (src/hooks/pound_stomp.asm)
  { pc = 0x006458, bytes = { 0x20, 0x36, 0xF6, 0xAB } },         -- $00E458 DrawMarioAndYoshi's end (src/hooks/pound_draw.asm)
  { pc = 0x007823, bytes = { 0xA2, 0x00, 0x8E, 0x04, 0x74 } },   -- $00F823 the camera's scroll-down path (src/hooks/pound_camera.asm)
}

local PRG = emu.memType.snesPrgRom
function yt.vanilla_physics()
  for _, h in ipairs(yt.HOOKS) do
    for i, b in ipairs(h.bytes) do emu.write(h.pc + i - 1, b, PRG) end
  end
end

local function s8(v) return v >= 0x80 and v - 0x100 or v end
local function s16(v) return v >= 0x8000 and v - 0x10000 or v end
yt.s8 = s8

-- wait until Mario stands and is free to move
function yt.settle()
  local n = 0
  repeat
    rf.wait(1); n = n + 1
    rf.assert(n < 600, "Mario never got control")
  until rf.read("player_anim") == 0 and rf.read("player_in_air") == 0 and rf.read("sprite_lock") == 0
    and rf.read("player_frozen") == 0
  rf.wait(10)
end

-- wait until Mario stands still on the ground (no X speed left from a walk: yt.settle does not wait for it)
function yt.still()
  local n = 0
  repeat
    rf.wait(1); n = n + 1
    rf.assert(n < 300, "Mario never stood still")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0 and rf.read("player_anim") == 0
  rf.wait(2)
end

-- Cold boot into opts.level (default 105) with opts.powerup; on a green Yoshi unless opts.yoshi is false (or another
-- colour). Every other sprite is erased (CORE-029: sprite $BD walks in from x 183 and knocks Mario off Yoshi a few
-- seconds into level 105) unless opts.sprites. Mario stands still, in control.
function yt.enter(opts)
  opts = opts or {}
  local yoshi = opts.yoshi
  if yoshi == nil then yoshi = yt.GREEN end
  rf.smw.enter_level(opts.level or yt.LEVEL, { yoshi = yoshi or nil, powerup = opts.powerup })
  if not opts.sprites then yt.clear_sprites() end
  yt.settle()
  if yoshi then rf.assert(rf.read("riding_yoshi") ~= 0, "Mario is not riding Yoshi") end
end

-- erase every sprite but Yoshi (status 0; their load flags stay set, so they do not come back)
function yt.clear_sprites()
  local keep = rf.read("yoshi_slot") - 1
  for i = 0, 21 do
    if i ~= keep then rf.write("spr_status", 0, i) end
  end
end

-- A standing jump. B is pressed and held until takeoff; from then on frame t (0 = the takeoff frame) gets B if b(t).
-- opts.hold = buttons held the whole time, opts.max = frames to wait for the landing (default 300), opts.each(t, tr)
-- runs after every recorded frame (t = nil before takeoff). Returns tr: tr.h[t] = height above takeoff (px),
-- tr.v[t] = $7D, tr.st[t] = fl_st, tr.peak / tr.peak_f = highest point and its first frame, tr.land = the frame Mario
-- is on the ground again (nil if he is not within opts.max frames).
function yt.jump(b, opts)
  opts = opts or {}
  local y0 = rf.read("player_y")
  local tr = { h = {}, v = {}, st = {}, peak = -1e9 }
  local t, nextb = nil, true
  for _ = 0, (opts.max or 300) do
    local btn = {}
    if nextb then btn[#btn + 1] = "b" end
    for _, k in ipairs(opts.hold or {}) do btn[#btn + 1] = k end
    rf.hold(btn, 1)
    local air = rf.read("player_in_air")
    if t then t = t + 1 elseif air ~= 0 then t = 0 end
    if t then
      tr.h[t] = s16((y0 - rf.read("player_y")) & 0xFFFF)
      tr.v[t] = s8(rf.read("player_y_speed"))
      tr.st[t] = rf.read("fl_st")
      if tr.h[t] > tr.peak then tr.peak, tr.peak_f = tr.h[t], t end
    end
    if opts.each then opts.each(t, tr) end
    if t then
      if air == 0 and t > 0 then tr.land = t; break end
      nextb = b(t + 1)
    end
  end
  rf.assert(t ~= nil, "no takeoff")
  return tr
end

-- frames of a trace in flutter state s (2 = kicking): count, first, last
function yt.frames_in(tr, s)
  local n, first, last = 0, nil, nil
  for t = 0, #tr.st do
    if tr.st[t] == s then n = n + 1; first = first or t; last = t end
  end
  return n, first, last
end

-- Sound recorder: AddmusicK's writes of a new SFX to APU port 0 ($1DF9 SFX) and port 3 ($1DFC SFX) from its main
-- loop in bank $0E (as hacks/screwloose/tests/lib/flashsync.lua watches them). Set rec.t every frame (yt.jump's
-- `each`); a write during a pass is logged with the t of the frame before it. rec:count(port, id, t0, t1).
function yt.listen_sfx()
  local rec = { list = {}, t = -1 }
  local function cb(port) return function(_, v) if v ~= 0 then rec.list[#rec.list + 1] = { t = rec.t, port = port, v = v } end end end
  rec.refs = { { emu.addMemoryCallback(cb(0), emu.callbackType.write, 0x0E2140, 0x0E2140), 0x0E2140 },
               { emu.addMemoryCallback(cb(3), emu.callbackType.write, 0x0E2143, 0x0E2143), 0x0E2143 } }
  function rec:stop()
    for _, r in ipairs(self.refs) do emu.removeMemoryCallback(r[1], emu.callbackType.write, r[2], r[2]) end
  end
  function rec:count(port, id, t0, t1)
    local n = 0
    for _, e in ipairs(self.list) do
      if e.port == port and e.v == id and e.t >= t0 and e.t <= t1 then n = n + 1 end
    end
    return n
  end
  return rec
end

-- Smoke puffs (smoke sprite 1) spawned while listening: write callbacks on SmokeSpriteNumber (packs/smw/RAM.md
-- smoke_num, BW-RAM $4017C0-$4017C3) from either CPU; rec.list holds { t = rec.t, slot } per puff (read its place
-- from smoke_x / smoke_y). The callback gets the address the CPU wrote (e.g. $B177C3 from bank $B1's BW-RAM image),
-- so the slot is taken from its low 13 bits.
function yt.listen_puffs()
  local BW = emu.memType.snesSaveRam
  local rec = { list = {}, t = -1, refs = {} }
  for _, cpu in ipairs({ "snes", "sa1" }) do
    local ref = emu.addMemoryCallback(function(a, v)
      if v == 1 then
        local i = (a & 0x1FFF) - 0x17C0
        rec.list[#rec.list + 1] = { t = rec.t, slot = i }
      end
    end, emu.callbackType.write, 0x17C0, 0x17C3, emu.cpuType[cpu], BW)
    rec.refs[#rec.refs + 1] = { ref, cpu }
  end
  function rec:stop()
    for _, r in ipairs(self.refs) do
      emu.removeMemoryCallback(r[1], emu.callbackType.write, 0x17C0, 0x17C3, emu.cpuType[r[2]], emu.memType.snesSaveRam)
    end
  end
  return rec
end

-- Vanilla sprite `num` standing at level pixel (x, y); its init runs next frame. What the game's spawner does
-- (SMW-069; the same steps as hacks/screwloose/tests/lib/screwtest.lua): zero the tables ZeroSpriteTables clears
-- (SMWDisX bank_07.asm:921-958) at their SA-1 addresses (UberASMTool21 asm/base/uber_defines.asm), copy the vanilla
-- tweakers (SMW_U.sym:11913-11918, unchanged on our base), not from the level's list ($161A = $FF), status 1.
local BUS = emu.memType.snesMemory
local T = { num = 0x3200, y_lo = 0x3216, x_lo = 0x322C, status = 0x3242, y_hi = 0x3258, x_hi = 0x326E,
  t1656 = 0x75D0, t1662 = 0x75EA, t166e = 0x7600, t167a = 0x7616, t1686 = 0x762C, t190f = 0x7658,
  obj_attr = 0x33B8, index_in_level = 0x7578, extra_bits = 0x6040 }
local ZERO = { 0x30D8, 0x3284, 0x329A, 0x32B0, 0x3334, 0x334A, 0x3376, 0x33CE, 0x32C6, 0x32DC, 0x32F2,
  0x3308, 0x7FD6, 0x758E, 0x331E, 0x30B6, 0x74DE, 0x309E, 0x74C8, 0x7562, 0x754C, 0x33FA, 0x3410, 0x33E4,
  0x3360, 0x74F4, 0x766E, 0x75BA, 0x75A4, 0x7536, 0x7642 }
local TWEAK = { t1656 = 0x07F26C, t1662 = 0x07F335, t166e = 0x07F3FE, t167a = 0x07F4C7, t1686 = 0x07F590,
  t190f = 0x07F659 }
local function rd(a) return emu.read(a, BUS, false) end
local function wr(a, v) emu.write(a, v & 0xFF, BUS) end

function yt.spawn(num, x, y)
  local i
  for s = 21, 0, -1 do if rd(T.status + s) == 0 then i = s; break end end
  rf.assert(i, "no free sprite slot")
  for _, a in ipairs(ZERO) do wr(a + i, 0) end
  wr(T.x_lo + i, x); wr(T.x_hi + i, x >> 8); wr(T.y_lo + i, y); wr(T.y_hi + i, y >> 8)
  wr(T.index_in_level + i, 0xFF)
  wr(T.num + i, num)
  for k, a in pairs(TWEAK) do wr(T[k] + i, rd(a + num)) end
  wr(T.obj_attr + i, rd(TWEAK.t166e + num) & 0x0F)
  wr(T.extra_bits + i, 0)
  wr(T.status + i, 1)
  return i
end

-- Eggs (design/eggs.md): PIXI custom sprite yt.EGG (shared/eggs.asm !egg_sprite) in status 8, its state in spr_c2.
yt.EGG = 0x00
yt.EGS = { new = 0, line = 1, held = 2, thrown = 3, loose = 4 }
yt.GOOMBA = 0x0F
yt.MUSHROOM = 0x74

function yt.is_egg(i)
  return rf.read("spr_status", i) == 8 and (rf.read("pixi_extra_bits", i) & 0x08) ~= 0
    and rf.read("pixi_sprite_num", i) == yt.EGG
end

local function sprite_xy(i)
  return rf.read("spr_x_lo", i) + 256 * rf.read("spr_x_hi", i), rf.read("spr_y_lo", i) + 256 * rf.read("spr_y_hi", i)
end
yt.sprite_xy = sprite_xy

-- every egg (only state st if given), line eggs by position: { slot, st, pos, delay, colour, x, y }
function yt.eggs(st)
  local t = {}
  for i = 0, 21 do
    if yt.is_egg(i) and (st == nil or rf.read("spr_c2", i) == st) then
      local x, y = sprite_xy(i)
      t[#t + 1] = { slot = i, st = rf.read("spr_c2", i), pos = rf.read("spr_1594", i), delay = rf.read("spr_151c", i),
        colour = rf.read("spr_1528", i), x = x, y = y }
    end
  end
  table.sort(t, function(a, b) if a.pos ~= b.pos then return a.pos < b.pos end return a.slot < b.slot end)
  return t
end

function yt.yoshi_xy()
  local s = rf.read("yoshi_slot")
  rf.assert(s ~= 0, "no Yoshi")
  return sprite_xy(s - 1)
end

-- Yoshi (facing right) tongues a sprite `num` (default a Goomba) spawned in front of his mouth on his body row.
-- Returns true once the sprite is gone (swallowed; its slot may already hold the new egg), false after 90 frames.
function yt.feed(num)
  num = num or yt.GOOMBA
  local yx, yy = yt.yoshi_xy()
  local i = yt.spawn(num, yx + 28, yy + 16)
  rf.wait(2)
  rf.press({ "y" })
  for _ = 1, 90 do
    rf.wait(1)
    if rf.read("spr_status", i) == 0 or rf.read("spr_num", i) ~= num then rf.wait(30); return true end
  end
  return false
end

-- Aiming (design/eggs.md "Aiming and throwing"): states of eg_aim, as shared/eggs.asm !ega_*
yt.EGA = { idle = 0, windup = 1, aim = 2, throw = 3, recover = 4 }
-- !eg_pitcher (shared/eggs.asm) decides which poses the build has: 1 the derived pitcher frames (E-14), 0 Yoshi's own
-- frames with the egg at his snout (E-8b; the public export builds this). The build's flag is read from the source the
-- build used: the first `!eg_pitcher = N` line of $RF_HACK_DIR/shared/eggs.asm (the export edits that same file,
-- core/rf/export.py [[edit]]; asar's define is not in the ROM, so it cannot be read back from the build).
local function read_pitcher()
  local f = assert(io.open(rf.HACK .. "/shared/eggs.asm", "r"), "shared/eggs.asm not readable from RF_HACK_DIR")
  for line in f:lines() do
    local v = line:match("^!eg_pitcher%s*=%s*(%d+)")
    if v then f:close(); return tonumber(v) ~= 0 end
  end
  f:close()
  error("no `!eg_pitcher = N` line in shared/eggs.asm")
end
yt.PITCHER = read_pitcher()

-- shared/eggs.asm "Hold and throw": the egg's top-left from Yoshi, facing right. Pitcher frames: in his hand, the set S
-- where he holds it while aiming, and the release point R where a throw starts (gfx/src/yoshi_pitch.md "The egg").
-- Without them (design/eggs.md E-8b): at the tip of his snout, set and release alike (24, 2).
if yt.PITCHER then
  yt.SET_DX, yt.SET_DY = 8, -11
  yt.REL_DX, yt.REL_DY = 28, -6
else
  yt.SET_DX, yt.SET_DY = 24, 2
  yt.REL_DX, yt.REL_DY = 24, 2
end
-- vanilla moves Yoshi's head block by his frame (spr_1602, 0-12; SMWDisX bank_01.asm:14818-14836): across from the
-- standing frame's, YoshiHeadDispX - $0A (facing right); down, YoshiPositionY + YoshiHeadDispY
local HEAD_DX = { [0] = 0, -1, 0, -4, 0, 0, 0, 6, 0, 0, -10, -10, 0 }
local HEAD_DY = { [0] = 0, 1, 2, 0, 4, 0, 0, 12, 3, 3, 0, 0, 9 }

-- Yoshi + (dx, dy) for a 16-wide egg held in his head block: moved with the head by his frame, mirrored about his
-- sprite X + 8 (-dx) when he faces left (his own facing, spr_157c, as the head), as pixi/sprites/egg.asm EggAt.
-- Without the pitcher frames EggAt takes no head block and mirrors about his head (4 - dx) by Mario's facing, $76.
function yt.egg_at(dx, dy)
  local yx, yy = yt.yoshi_xy()
  if not yt.PITCHER then
    if rf.read("player_dir") == 0 then dx = 4 - dx end
    return yx + dx, yy + dy
  end
  local ys = rf.read("yoshi_slot") - 1
  local f = rf.read("spr_1602", ys)
  if HEAD_DX[f] then dx, dy = dx + HEAD_DX[f], dy + HEAD_DY[f] end
  if rf.read("spr_157c", ys) == 1 then dx = -dx end
  return yx + dx, yy + dy
end

-- the centre of the egg at the release point: where a throw starts and the cursor's origin
function yt.release_centre()
  local x, y = yt.egg_at(yt.REL_DX, yt.REL_DY)
  return x + 8, y + 8
end

-- Yoshi's Island angle (0..$2E00, design/eggs.md "Cursor") pointing along (dx, dy), screen y down, facing right
function yt.yi_angle(dx, dy)
  local i = math.floor(-math.atan(dy, dx) * 512 / (2 * math.pi) + 0.5)
  return (i + 64) * 64
end

-- press A (the front egg comes up) and wait for the aim; returns the held egg's slot
function yt.aim()
  rf.press({ "a" }, 1, 0)
  local n = 0
  while rf.read("eg_aim") ~= yt.EGA.aim do
    rf.wait(1); n = n + 1; rf.assert(n < 12, "no aim after A (eg_aim " .. rf.read("eg_aim") .. ")")
  end
  rf.assert(rf.read("eg_held") ~= 0, "aiming without a held egg")
  return rf.read("eg_held") - 1
end

-- from an aim: press A, hold the throw angle at `angle` (if given) until the launch; returns the thrown slot and the
-- frames from the press to the launch
function yt.throw(angle)
  local slot = rf.read("eg_held") - 1
  rf.hold({ "a" }, 1)
  local n = 0
  while rf.read("spr_c2", slot) ~= yt.EGS.thrown do
    if angle then rf.write("eg_angle", angle) end
    rf.wait(1); n = n + 1; rf.assert(n < 12, "the egg never left Yoshi's mouth")
  end
  return slot, n
end

-- a Map16 tile into the level's tile buffer at level pixel (x, y): collision sees it at once, the picture does not
-- (SMW-033: screen s at $40C800 + s * $1B0, 16 tiles a row; packs/smw/RAM.md map16_lo/hi). Horizontal levels only.
yt.SOLID = 0x130                           -- cement block (solid in every tileset, SMW-034)
function yt.block(x, y, tile)
  local tx, ty = x // 16, y // 16
  local i = (tx // 16) * 0x1B0 + ty * 16 + tx % 16
  emu.write(0x40C800 + i, (tile or yt.SOLID) & 0xFF, BUS)
  emu.write(0x41C800 + i, (tile or yt.SOLID) >> 8, BUS)
end

-- the Map16 tile at level pixel (x, y) (same buffer as yt.block)
function yt.tile(x, y)
  local tx, ty = x // 16, y // 16
  local i = (tx // 16) * 0x1B0 + ty * 16 + tx % 16
  return emu.read(0x41C800 + i, BUS, false) * 256 + emu.read(0x40C800 + i, BUS, false)
end

-- the PPU's OAM: every tile `tile` on `page` (0/1) that is on screen: { x, y } list
function yt.oam_tiles(tile, page)
  local t = {}
  for k = 0, 127 do
    local y = emu.read(k * 4 + 1, emu.memType.snesSpriteRam, false)
    local n = emu.read(k * 4 + 2, emu.memType.snesSpriteRam, false)
    local a = emu.read(k * 4 + 3, emu.memType.snesSpriteRam, false)
    if n == tile and (a & 1) == page and y < 0xE0 then
      t[#t + 1] = { x = emu.read(k * 4, emu.memType.snesSpriteRam, false), y = y, attr = a }
    end
  end
  return t
end

-- Ground pound (design/pound.md): pd_state values, as shared/pound.asm !pds_* and !pde_*
yt.PDS = { idle = 0, hang = 7, impact = 8, free = 12 }
yt.PDE = { none = 0, land = 1, bounce = 2, ride = 3, halt = 4, room = 5 }
yt.POUND_FREEZE = 22           -- frames without a move after the trigger frame (YI: 3 + 3 + 2 + 2 + 2 + 2 + 8)

-- a standing jump: B pressed and held `b` frames (default 12), then `air` frames with nothing held (default 0)
function yt.hop(b, air)
  rf.hold({ "b" }, b or 12)
  if air and air > 0 then rf.hold({}, air) end
  rf.assert(rf.read("player_in_air") ~= 0, "the hop did not leave the ground")
end

-- hold `buttons` one frame at a time until the pound starts (pd_state 1) or `max` frames pass; returns the frames held
-- (nil if it never started). `each(i)` runs after held frame i.
function yt.hold_until_pound(buttons, max, each)
  for i = 1, max or 30 do
    rf.hold(buttons, 1)
    if each then each(i) end
    if rf.read("pd_state") ~= 0 then return i end
  end
  return nil
end

-- wait (pad as `buttons`) until the pound is over and Mario stands; returns the frames waited
function yt.pound_over(buttons, max)
  local n = 0
  repeat
    rf.hold(buttons or {}, 1); n = n + 1
    rf.assert(n < (max or 300), "the pound never ended (state " .. rf.read("pd_state") .. ")")
  until rf.read("pd_state") == 0 and rf.read("player_in_air") == 0
  return n
end

return yt
