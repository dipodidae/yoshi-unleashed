-- Ways out and platforms (design/pillars.md "Pound rules" row "Ends"; design/pound.md "Ways out", "The tiles under his
-- feet"): a drop onto a sprite platform (the grey falling platform, $C4) lands on it ($1471): the impact comes with
-- Mario standing on it above the ground, not through it. A drop into water (liquid tiles, page 0 $002, under him)
-- ends the pound there (pd_ends = halt) and gives the pad back: B swims him up. A drop into a pit (the ground under
-- him cut away to the level's bottom) ends the pound with the death (halt), not stuck in it. Tiles go into the level's
-- tile buffer while he hangs (collision only: yt.block).
-- @timeout 200
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local WATER, AIR = 0x002, 0x025                    -- page 0 liquids are $000-$005 (bank_00.asm:13039-13042)
local PLATFORM = 0xC4                              -- grey platform that falls (bank_01.asm:427)

-- hop, pound, and once it hangs put Mario at `y` and call place(); returns the frames until `done()` or nil
local function pound(y, place, done, max)
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  rf.hold({}, 2)
  rf.write("player_y", y)
  if place then place() end
  for n = 1, max or 120 do
    rf.hold({}, 1)
    if done() then return n end
  end
end

-- wait until he stands on the ground again
local function land()
  local n = 0
  repeat rf.hold({}, 1); n = n + 1; rf.assert(n < 200, "he never landed") until rf.read("player_in_air") == 0
  yt.still()
end

-- the tile columns under Yoshi's feet (Mario + 5 and + 11)
local function feet_cols()
  local x, c, list = rf.read("player_x"), {}, {}
  c[(x + 5) // 16] = true
  c[(x + 11) // 16] = true
  for k in pairs(c) do list[#list + 1] = k end
  return list
end

rf.test("pound: lands on a sprite platform, ends in water and in a pit", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.still()
  local y0 = rf.read("player_y")
  local ground = y0 + 48                           -- the ground's top: Yoshi's feet standing

  -- 1. a sprite platform 3 tiles over the ground
  local slot
  local on = pound(y0 - 140, function()
    slot = yt.spawn(PLATFORM, yt.yoshi_xy() - 8, ground - 48)
  end, function() return rf.read("pd_state") == yt.PDS.impact end)
  rf.assert(on, "the drop onto the platform never landed")
  rf.assert(rf.read("stand_on_sprite") ~= 0, "the impact is not on the sprite platform ($1471)")
  rf.assert(rf.read("player_y") < y0 - 16, string.format("Mario at %d on the impact: through the platform to the ground (%d)",
    rf.read("player_y"), y0))
  yt.pound_over()
  rf.write("spr_status", 0, slot)
  rf.hold({}, 2)
  land()
  rf.assert_eq(rf.read("player_y"), y0, "not back on the ground after the platform")

  -- 2. water: 3 rows of liquid tiles over the ground under his feet
  local cols = feet_cols()
  local wet = pound(y0 - 120, function()
    for _, c in ipairs(cols) do
      for r = 1, 3 do yt.block(c * 16, ground - 16 * r, WATER) end
    end
  end, function() return rf.read("player_in_water") ~= 0 end)
  rf.assert(wet, "the drop never reached the water")
  rf.hold({}, 2)
  rf.assert_eq(rf.read("pd_state"), 0, "the pound did not end in the water")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.halt, "how the pound ended in the water")
  local up
  for _ = 1, 20 do
    rf.hold({ "b" }, 1)
    if yt.s8(rf.read("player_y_speed")) < 0 then up = true; break end
  end
  rf.assert(up, "B did not swim him up: the pad is still locked")
  for _, c in ipairs(cols) do
    for r = 1, 3 do yt.block(c * 16, ground - 16 * r, AIR) end
  end
  land()

  -- 3. a pit: the ground under his feet cut away to the level's bottom
  cols = feet_cols()
  local dead = pound(y0 - 40, function()
    for _, c in ipairs(cols) do
      for y = ground, 0x1A0, 16 do yt.block(c * 16, y, AIR) end
    end
  end, function() return rf.read("player_anim") == 9 end, 150)
  rf.assert(dead, "the drop into the pit never died")
  rf.hold({}, 2)                                   -- main: sees the animation on the next frame
  rf.assert_eq(rf.read("pd_state"), 0, "the pound still runs in the death")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.halt, "how the pound ended in the pit")
  rf.pass("landed on the platform; ended in the water (B swims); ended with the death in the pit")
end)
