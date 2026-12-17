-- The landing (design/pillars.md pillar 14, rules "Pad", "States"; design/pound.md "Squash and recovery"): in the
-- impact's 3-frame hold and the 5 landing frames nothing steers or jumps (Right held, Mario stays put), but a B press
-- made in them is kept and jumps on the first free frame (state 12); so is one made in the drop 3 frames before the
-- impact, not one made 10 frames before it; with Down alone held he stays planted in state 12 (Yoshi ducks) until Down
-- is let go, and that held Down does not start another pound in the next jump until it is pressed again.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local HOLD = 3                                     -- the impact's hold (shared/pound.asm !pd_impact_stop)

-- a pound from a stand jump; returns once it has landed (the impact frame) with the frames from the trigger to it.
-- `y`: Mario put there on the 2nd frame of the hang (a longer drop); `b`: B pressed on that frame after the trigger,
-- which must be in the drop
local function pound_down(b, y)
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  local n = 0
  while rf.read("pd_state") ~= yt.PDS.impact do
    n = n + 1
    if n == b then
      rf.assert(rf.read("pd_state") == yt.PDS.hang and rf.read("pd_timer") == 0, "the B press is not in the drop")
    end
    rf.hold(n == b and { "b" } or {}, 1)
    if n == 2 and y then rf.write("player_y", y) end
    rf.assert(n < 120, "the pound never landed")
  end
  return n
end

-- after the impact: the frame Mario leaves the ground (nil if he stays within 20)
local function jump_after()
  for f = 1, 20 do
    rf.hold({}, 1)
    if rf.read("player_in_air") ~= 0 then return f end
  end
end

rf.test("pound: the landing locks the pad, keeps a jump, holds while Down", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.settle()
  local y0 = rf.read("player_y")

  pound_down()                                     -- a B press on the 2nd landing frame: kept
  local x0 = rf.read("player_x")
  rf.hold({ "right" }, 1)
  rf.hold({ "right", "b" }, 1)
  rf.assert_eq(rf.read("player_in_air"), 0, "B jumped in the landing")
  local jumped
  for f = 3, 10 + HOLD do
    rf.hold({ "right" }, 1)
    if f <= 5 + HOLD then
      rf.assert_eq(rf.read("player_x"), x0, "Mario moved in the landing (frame " .. f .. ")")
      rf.assert_eq(rf.read("player_in_air"), 0, "Mario left the ground in the landing (frame " .. f .. ")")
    end
    if not jumped and rf.read("player_in_air") ~= 0 then jumped = f end
  end
  rf.assert_eq(jumped, 6 + HOLD, "the kept jump's frame after the impact (the first free one)")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.bounce, "the kept jump ended the pound in the air")
  yt.settle()

  local high = pound_down(nil, y0 - 120)           -- a drop of about 15 frames: B late in it is kept, early is not
  rf.assert(jump_after() == nil, "the pound jumped by itself")
  yt.settle()
  rf.assert_eq(pound_down(high - 3, y0 - 120), high, "a B press in the drop changed its length")
  rf.assert_eq(jump_after(), 6 + HOLD, "a B press 3 frames before the impact did not jump on the first free frame")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.bounce, "the late B's jump ended the pound in the air")
  yt.settle()
  rf.assert_eq(pound_down(high - 10, y0 - 120), high, "a B press in the drop changed its length")
  rf.assert(jump_after() == nil, "a B press 10 frames before the impact jumped")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.land, "the pound did not end with its landing")
  yt.settle()

  pound_down()                                     -- Down held: planted in state 12
  for f = 1, 30 do
    rf.hold({ "down" }, 1)
    if f >= 5 + HOLD then rf.assert_eq(rf.read("pd_state"), yt.PDS.free, "Down held: state " .. f .. " frames after the impact") end
  end
  rf.hold({ "down", "b" }, 12)                     -- the held Down does not start another pound in the next jump
  rf.assert(rf.read("player_in_air") ~= 0, "no jump out of the planted landing")
  rf.assert_eq(rf.read("pd_state"), 0, "the jump out of state 12 did not end the pound")
  rf.assert(yt.hold_until_pound({ "down" }, 10) == nil, "Down held from the landing started another pound")
  rf.hold({}, 1)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 12), 8, "a fresh Down in that jump did not start a pound")
  yt.pound_over()
  rf.pass(string.format("landing locked %d + 5 frames; the kept B and one 3 frames early jumped on the first free " ..
    "frame, one 10 early did not; Down planted him", HOLD))
end)
