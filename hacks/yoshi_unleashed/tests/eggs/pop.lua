-- A full line (design/pillars.md pillar 7, design/eggs.md "The line", "Loose eggs"): the 7th egg pops the front egg
-- off (6 stay in the line); a loose egg nobody takes is gone when its 255 frames run out; the next popped egg flies
-- up, lands, and Yoshi takes it back by touching it (a full line then pops its front egg again).
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function one_loose()
  local loose = yt.eggs(yt.EGS.loose)
  rf.assert_eq(#loose, 1, "loose eggs")
  return loose[1].slot
end

rf.test("eggs: the 7th egg pops the front one; loose eggs time out; Yoshi takes one back", function()
  yt.enter()
  for k = 1, 7 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.assert_eq(rf.read("eg_count"), 6, "eggs in the line")
  rf.assert_eq(rf.read("eg_popped"), 1, "eggs popped")
  local slot = one_loose()
  local left = rf.read("spr_1540", slot)
  rf.assert(left <= 255 and left > 200, "a popped egg's frames left: " .. left)
  rf.wait(left - 8)
  rf.assert(yt.is_egg(slot) and rf.read("spr_c2", slot) == yt.EGS.loose, "the loose egg went early")
  rf.wait(16)
  rf.assert(not yt.is_egg(slot), "the loose egg outlived its timer")

  rf.assert(yt.feed(), "swallow 8")
  rf.assert_eq(rf.read("eg_popped"), 2, "eggs popped")
  slot = one_loose()
  local n = 0
  repeat rf.wait(1); n = n + 1; rf.assert(n < 90, "the popped egg never landed")
  until rf.read("spr_blocked", slot) & 0x04 ~= 0
  local yx = yt.yoshi_xy()
  rf.assert(yt.sprite_xy(slot) - yx >= 24, "the popped egg landed on Yoshi")
  n = 0
  repeat rf.hold({ "right" }, 1); n = n + 1; rf.assert(n < 120, "Yoshi never took the loose egg back")
  until rf.read("spr_c2", slot) == yt.EGS.line
  rf.assert_eq(rf.read("spr_1594", slot), 6, "the taken-back egg's line position")
  rf.assert_eq(rf.read("eg_count"), 6, "eggs in the line")
  rf.assert_eq(rf.read("eg_popped"), 3, "the full line popped its front egg again")
  rf.pass()
end)
