-- Throw juice (design/eggs.md "Trail", "Cursor"; human at the gate: "in smw2 it leaves abit of a trail", "the target
-- doesnt look like smw2 and it should and it should animate blinkinhly"): a thrown egg leaves vanilla's star sparkle
-- (minor extended sprite $05) every 2nd frame of its flight, where it was, never in a busy slot; the cursor blinks:
-- its quarters swap palette 4 (red) and 2 (yellow) every 4 frames, and step 1 px out every 8.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local SPARKLE, CURSOR = 0x05, 0x69
local BW = emu.memType.snesSaveRam

rf.test("eggs: a sparkle trail behind a thrown egg; a blinking, pulsing cursor", function()
  yt.enter()
  for k = 1, 2 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 30)
  yt.settle()

  yt.aim()
  local pals, spans = {}, {}
  for _ = 1, 16 do                                   -- the cursor over 16 frames: both palettes, both spreads
    rf.wait(1)
    local q = yt.oam_tiles(CURSOR, 0)
    rf.assert_eq(#q, 4, "cursor quarters in OAM")
    local xmin, xmax = 999, -999
    for _, t in ipairs(q) do
      pals[(t.attr >> 1) & 7] = true
      xmin, xmax = math.min(xmin, t.x), math.max(xmax, t.x)
    end
    spans[xmax - xmin] = true
  end
  rf.assert(pals[4] and pals[2], "the cursor does not blink between palettes 4 and 2")
  rf.assert(spans[8] and spans[10], "the cursor's arms do not pulse (quarter spreads 8 and 10 px)")

  -- the spawns, from either CPU: writes of $05 to MinExtSpriteNumber (BW-RAM $4017F0-$4017FB)
  local spawns = {}
  local refs = {}
  for _, cpu in ipairs({ "snes", "sa1" }) do
    refs[#refs + 1] = { emu.addMemoryCallback(function(a, v)
      if v == SPARKLE then spawns[#spawns + 1] = { slot = a - 0x17F0, f = rf.frame() } end
    end, emu.callbackType.write, 0x17F0, 0x17FB, emu.cpuType[cpu], BW), cpu }
  end
  local slot = yt.throw(yt.yi_angle(1, 0))
  local f0 = rf.frame()
  local path = {}
  for _ = 1, 24 do
    if not yt.is_egg(slot) then break end
    local x, y = yt.sprite_xy(slot)
    path[#path + 1] = { x = x, y = y }
    rf.wait(1)
  end
  for _, r in ipairs(refs) do
    emu.removeMemoryCallback(r[1], emu.callbackType.write, 0x17F0, 0x17FB, emu.cpuType[r[2]], BW)
  end
  rf.assert(#spawns >= 8, string.format("%d trail sparkles in %d frames of flight", #spawns, #path))
  for i = 2, #spawns do
    rf.assert_eq(spawns[i].f - spawns[i - 1].f, 2, "frames between two trail sparkles")
  end
  -- each sparkle stands where the egg was: its x low byte within 8 px of a path point, behind the egg's x
  local ey = path[1].y
  for k = 0, 11 do
    if emu.read(0x17F0 + k, BW, false) == SPARKLE then
      local sx = emu.read(0x1808 + k, BW, false) + 256 * emu.read(0x18EA + k, BW, false)
      local sy = emu.read(0x17FC + k, BW, false)
      local near = false
      for _, p in ipairs(path) do if math.abs(sx - (p.x + 4)) <= 8 then near = true end end
      rf.assert(near, string.format("a sparkle at x %d is off the egg's path", sx))
      rf.assert(math.abs(sy - ((ey + 4) & 0xFF)) <= 2, string.format("a sparkle at y %d, the egg flew at %d", sy, ey + 4))
    end
  end
  rf.log(string.format("%d sparkles over %d frames from frame %d", #spawns, #path, f0))
  rf.pass()
end)
