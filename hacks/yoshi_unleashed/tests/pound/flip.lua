-- The flip (design/pillars.md pillar 13; design/pound.md "The flip"): Mario and Yoshi somersault forward together in
-- the freeze. The turned copy in WRAM (uberasm/level/pound_gfx.asm) is a Lua quarter turn counter-clockwise of each
-- source block (Yoshi's head and duck body, small and big Mario's riding blocks, whose sources are where vanilla points
-- Mario's dynamic tiles in the air); in a pound the steps run tuck (3 frames), quarter (3), half (2), three quarters
-- (2), tuck (2), and on each the PPU's OAM shows the pair's 4 blocks (Mario $00/$02, Yoshi $06/$08) turned about the
-- middle of their box (clockwise facing right, counter-clockwise facing left), both flip bits toggled on the half and
-- three-quarter steps, while the dynamic tiles point at the turned copy on the quarter steps and at his duck body on
-- the others; Mario's cape is not drawn in the flip. Caped Mario both facings, then small Mario (his own turned blocks).
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local WRAM, OAM = emu.memType.snesWorkRam, emu.memType.snesSpriteRam
local BUF = 0x0900
local TURNS = {   -- source (WRAM offset, 16-tile-wide sheet), destination in the buffer (shared/pound.asm)
  { 0x8500, BUF + 0x000, "Yoshi's head" }, { 0x8940, BUF + 0x080, "Yoshi's duck body" },
  { 0x5800, BUF + 0x100, "small top" }, { 0x5C00, BUF + 0x180, "small bottom" },
  { 0x3840, BUF + 0x200, "big top" }, { 0x5000, BUF + 0x280, "big bottom" },
}
local STEPS = { [1] = "tuck", [2] = "quarter", [3] = "half", [4] = "three" }
local WANT = { 1, 1, 1, 2, 2, 2, 3, 3, 4, 4, 1, 1 }   -- the step shown 1..12 frames after the trigger

local function rd(a) return emu.read(a, WRAM, false) end

-- pixel (x, y) of a 16x16 block: tiles at t[1] (top-left), t[2] (top-right), t[3], t[4]
local function px(t, x, y)
  local b = t[(y >= 8 and 3 or 1) + (x >= 8 and 1 or 0)]
  local r, c = y % 8, 7 - x % 8
  local v = 0
  for p, o in ipairs({ 0, 1, 16, 17 }) do v = v | (((rd(b + 2 * r + o) >> c) & 1) << (p - 1)) end
  return v
end

local function check_turn(src, dst, name)
  local s = { src, src + 32, src + 0x200, src + 0x220 }
  local d = { dst, dst + 32, dst + 64, dst + 96 }
  for y = 0, 15 do
    for x = 0, 15 do
      local want, got = px(s, 15 - y, x), px(d, x, y)
      rf.assert_eq(got, want, string.format("%s turned: pixel (%d, %d)", name, x, y))
    end
  end
end

local function word(name, i) return rf.read(name, i) + 256 * rf.read(name, i + 1) end

-- the pair's 4 blocks in the PPU's OAM: { [tile] = { x, y, attr } } (Mario's on palette 0, Yoshi's on his own)
local function blocks()
  local b = {}
  for k = 0, 127 do
    local y, t, a = emu.read(4 * k + 1, OAM, false), emu.read(4 * k + 2, OAM, false), emu.read(4 * k + 3, OAM, false)
    if y < 0xF0 and a & 1 == 0 and (t == 0x00 or t == 0x02 or t == 0x04 or t == 0x06 or t == 0x08) and not b[t] then
      local hi = (emu.read(512 + k // 4, OAM, false) >> (2 * (k % 4))) & 1
      local x = emu.read(4 * k, OAM, false) + 256 * hi
      if x >= 256 then x = x - 512 end
      if y >= 0xE0 then y = y - 256 end
      b[t] = { x = x, y = y, attr = a }
    end
  end
  return b
end

local function turn(dx, dy, step, right)
  if step == 3 then return -dx, -dy end
  local cw = (step == 2) == right                   -- a quarter forward is clockwise facing right
  if cw then return -dy, dx end
  return dy, -dx
end

local function flip(dir, small)
  local mt, mb = BUF + 0x200, BUF + 0x280            -- big Mario's turned blocks (cape and fire share them)
  if small then mt, mb = BUF + 0x100, BUF + 0x180 end
  local who = dir .. (small and " (small)" or "")
  rf.hold({ dir }, 12)
  yt.still()
  local right = dir == "right"
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, who .. ": no pound")
  local shown, ptr, oam = {}, {}, {}
  for f = 1, 13 do
    rf.hold({}, 1)
    shown[f] = rf.read("pd_shown")
    ptr[f] = { yh = word("player_gfx_ptrs", 6), yb = word("player_gfx_ptrs", 8), mt = word("player_gfx_ptrs", 0),
      mb = word("player_gfx_ptrs", 2) }
    oam[f - 1] = blocks()                            -- the PPU shows the frame before
  end
  for f = 1, #WANT do
    rf.assert_eq(STEPS[shown[f]], STEPS[WANT[f]], string.format("%s: the step shown %d frames after the trigger", who, f))
  end
  local base = oam[2]                                -- a tuck frame: the blocks where vanilla put them
  for _, t in ipairs({ 0x00, 0x02, 0x06, 0x08 }) do rf.assert(base[t], string.format("%s: no block $%02X in the tuck", who, t)) end
  local x0, x1, y0, y1 = 1e9, -1e9, 1e9, -1e9
  for _, b in pairs(base) do
    x0, x1, y0, y1 = math.min(x0, b.x), math.max(x1, b.x), math.min(y0, b.y), math.max(y1, b.y)
  end
  local cx, cy = (x0 + x1 + 16) // 2, (y0 + y1 + 16) // 2
  for f = 1, #WANT do
    local step, o = WANT[f], oam[f]
    for _, t in ipairs({ 0x00, 0x02, 0x06, 0x08 }) do
      rf.assert(o[t], string.format("%s: block $%02X missing %d frames after the trigger", who, t, f))
      local ex, ey, ea = base[t].x, base[t].y, base[t].attr
      if step >= 2 then
        local dx, dy = turn(base[t].x + 8 - cx, base[t].y + 8 - cy, step, right)
        ex, ey = cx + dx - 8, cy + dy - 8
        if step ~= 2 then ea = ea ~ 0xC0 end
      end
      rf.assert(o[t].x == ex and o[t].y == ey and o[t].attr == ea, string.format(
        "%s, %s (frame %d): block $%02X at (%d, %d) attr $%02X, expected (%d, %d) attr $%02X", who, STEPS[step], f, t,
        o[t].x, o[t].y, o[t].attr, ex, ey, ea))
    end
    local p = ptr[f]
    if step == 2 or step == 4 then
      rf.assert(p.yh == BUF and p.yb == BUF + 0x80, string.format("%s: Yoshi's turned blocks ($%04X, $%04X)", who, p.yh, p.yb))
      rf.assert(p.mt == mt and p.mb == mb, string.format("%s: Mario's turned blocks ($%04X, $%04X)", who, p.mt, p.mb))
    else
      rf.assert_eq(p.yb, 0x8940, who .. ": Yoshi's body in the tuck (his duck body)")
    end
  end
  for f = 1, #WANT do                                -- no cape (Mario's 16x16, OBJ $04) in the flip's frames
    rf.assert(oam[f][0x04] == nil, string.format("%s: the cape is drawn %d frames after the trigger", who, f))
  end
  if not small then rf.assert(oam[0][0x04] ~= nil, who .. ": no cape on the trigger frame (the test's rider is caped)") end
  yt.pound_over()
  yt.still()
  return oam
end

rf.test("pound: the flip turns Mario and Yoshi forward in quarter steps", function()
  yt.enter()
  rf.assert_eq(rf.read("pd_rot_ok"), 1, "no turned copy after the level load")
  for _, tr in ipairs(TURNS) do check_turn(tr[1], tr[2], tr[3]) end
  for _, f in ipairs({ { 0, 0x5800, 0x5C00, "small" }, { 1, 0x3840, 0x5000, "big" }, { 2, 0x3840, 0x5000, "caped" } }) do
    rf.write("powerup", f[1])                        -- in the air, not pounding: vanilla's riding blocks
    rf.wait(10)
    yt.hop(20, 0)
    rf.assert(word("player_gfx_ptrs", 0) == f[2] and word("player_gfx_ptrs", 2) == f[3], string.format(
      "%s Mario's riding blocks in the air at $%04X / $%04X", f[4], word("player_gfx_ptrs", 0), word("player_gfx_ptrs", 2)))
    yt.still()
  end
  rf.hold({ "right" }, 40)
  flip("right")
  flip("left")
  rf.write("powerup", 0)
  rf.wait(10)
  flip("right", true)
  rf.pass("the turned copy is exact; quarter, half, three quarters about the pair's middle, both facings, small too")
end)
