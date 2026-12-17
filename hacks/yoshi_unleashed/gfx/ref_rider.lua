-- Review aid for the pitcher frames (gfx/ref_yoshi.py review), not a test suite: caped Mario stands on green Yoshi
-- in level 105, facing right, and the PPU's OAM, VRAM and CGRAM are dumped (core/lua/gfx.lua) with Yoshi's position
-- into build/test-results/ref_rider/, so the review can draw Mario in front of the frames as the game does.
--   ./rf test yoshi_unleashed gfx/ref_rider.lua
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local gfx = require("gfx")
local yt = require("yoshitest")

rf.test("ref: caped Mario on Yoshi, OAM/VRAM/CGRAM for the pitcher review", function()
  yt.enter({ powerup = 2 })
  rf.wait(20)
  local s = rf.read("yoshi_slot") - 1
  rf.assert_eq(rf.read("spr_157c", s), 0, "Yoshi faces right")
  local f = assert(io.open(rf.OUT .. "/ride_right.txt", "w"))
  f:write(string.format("yoshi_frame=%d\nyoshi_dir=%d\n", rf.read("spr_1602", s), rf.read("spr_157c", s)))
  f:close()
  gfx.snap("ride_right")
  rf.pass()
end)
