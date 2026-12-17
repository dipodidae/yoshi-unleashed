-- The trigger (design/pillars.md pillar 12, rule "Trigger"; design/pound.md "One frame of the pound"): on Yoshi in
-- the air, Down held alone starts the pound on its 8th frame and 7 frames do nothing; Down+Right never does; Down
-- held from the ground (a ducking jump) does nothing until it is let go and pressed again, in the same jump. The
-- trigger frame plays "Pound flip" ($1DF9 $37, design/sfx.md).
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local FLIP = 0x37

rf.test("pound: Down alone on 8 airborne frames starts it", function()
  yt.enter()
  local started = rf.read("pd_started")

  yt.hop(12, 4)                                    -- 7 frames of Down: nothing
  rf.assert(yt.hold_until_pound({ "down" }, 7) == nil, "7 frames of Down started a pound")
  rf.hold({}, 1)
  rf.assert_eq(rf.read("pd_started"), started, "a pound started after 7 frames of Down")
  yt.settle()

  yt.hop(12, 4)                                    -- the 8th frame, with its sound
  local snd = yt.listen_sfx()
  snd.t = 0
  local n = yt.hold_until_pound({ "down" }, 30, function(i) snd.t = i end)
  snd:stop()
  rf.assert_eq(n, 8, "frames of Down before the pound started")
  rf.assert_eq(rf.read("pd_state"), 1, "state on the trigger frame")
  rf.assert_eq((rf.read("pd_started") - started) & 0xFF, 1, "pounds started")
  rf.assert_eq(snd:count(0, FLIP, n - 1, n), 1, "the flip sound on the trigger frame")
  yt.pound_over()
  yt.settle()

  yt.hop(12, 4)                                    -- Down+Right: never
  rf.assert(yt.hold_until_pound({ "down", "right" }, 30) == nil, "Down+Right started a pound")
  yt.settle()
  yt.hop(12, 4)                                    -- Down+Left: never
  rf.assert(yt.hold_until_pound({ "down", "left" }, 30) == nil, "Down+Left started a pound")
  yt.settle()

  rf.hold({ "down" }, 10)                          -- Down from the ground: latched through the jump
  rf.hold({ "down", "b" }, 12)
  rf.assert(rf.read("player_in_air") ~= 0, "the ducking jump did not leave the ground")
  rf.assert(yt.hold_until_pound({ "down" }, 10) == nil, "Down held from the ground started a pound")
  rf.hold({}, 1)                                   -- let go, press again: the 8th frame
  n = yt.hold_until_pound({ "down" }, 12)
  rf.assert_eq(n, 8, "frames of a fresh Down in the ducking jump before the pound")
  yt.pound_over()
  rf.pass(string.format("8th frame starts it with its sound; 7, Down+Left/Right and a held Down from the ground do not"))
end)
