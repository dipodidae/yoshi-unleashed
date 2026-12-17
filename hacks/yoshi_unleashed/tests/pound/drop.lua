-- Stop, then drop (design/pillars.md pillar 13, rules "States", "Freeze", "Drop"; design/pound.md): from the trigger
-- frame Mario stays put for 22 frames (the flip states 1-6 for 3, 3, 2, 2, 2, 2 frames, then the hang, state 7, for 8),
-- Right held all along; then he falls 7 or 8 px every frame ($7F) straight down until he lands; the impact (state 8)
-- holds 3 frames, the landing runs states 9, 10, 11, 11, 12 (5 frames), and then the pad is his again. Both facings.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

-- the state after each frozen frame: a state holds for its frames counting the one that set it (1 from the trigger)
local FLIP = { 1, 1, 2, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 7, 7, 7, 7, 7, 7, 7 }

local function pound(dir)
  rf.hold({ dir }, 20)                             -- walking: the pound has to take the speed away
  yt.hop(12, 4)
  local n = yt.hold_until_pound({ "down" }, 30)
  rf.assert_eq(n, 8, dir .. ": no pound on the 8th frame of Down")
  local x0, y0 = rf.read("player_x"), rf.read("player_y")
  local seq = {}
  for f = 1, yt.POUND_FREEZE do
    rf.hold({ dir, "down" }, 1)
    seq[f] = rf.read("pd_state")
    rf.assert_eq(rf.read("player_x"), x0, string.format("%s: Mario moved sideways %d frames after the trigger", dir, f))
    rf.assert_eq(rf.read("player_y"), y0, string.format("%s: Mario moved up or down %d frames after the trigger", dir, f))
  end
  for f = 1, #FLIP do
    rf.assert_eq(seq[f], FLIP[f], string.format("%s: state %d frames after the trigger", dir, f))
  end
  local steps, y, land = {}, y0, nil
  for f = 1, 120 do
    rf.hold({ dir }, 1)
    rf.assert_eq(rf.read("player_x"), x0, dir .. ": Mario moved sideways in the drop")
    if rf.read("player_in_air") == 0 then land = f; break end
    local ny = rf.read("player_y")
    steps[#steps + 1] = ny - y
    y = ny
  end
  rf.assert(land, dir .. ": the drop never landed")
  rf.assert(#steps >= 3, dir .. ": a drop of only " .. #steps .. " frames")
  for i, d in ipairs(steps) do
    rf.assert(d == 7 or d == 8, string.format("%s: drop frame %d moved %d px (7 or 8 expected)", dir, i, d))
  end
  rf.assert_eq(rf.read("pd_state"), yt.PDS.impact, dir .. ": state on the landing frame")
  local after = {}
  for f = 1, 10 do
    rf.hold({ dir }, 1)
    after[f] = rf.read("pd_state")
    if f <= 8 then rf.assert_eq(rf.read("player_x"), x0, dir .. ": Mario slid in the landing") end
  end
  local want = { 8, 8, 8, 9, 10, 11, 11, 12, 0 }
  for f = 1, #want do rf.assert_eq(after[f], want[f], string.format("%s: state %d frames after the impact", dir, f)) end
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.land, dir .. ": how the pound ended")
  rf.hold({ dir }, 10)
  rf.assert(rf.read("player_x") ~= x0, dir .. ": Mario did not walk on after the landing")
  yt.settle()
  return #steps
end

rf.test("pound: stop dead for 22 frames, drop at 7-8 px a frame, land", function()
  yt.enter()
  local r = pound("right")
  rf.hold({ "right" }, 60)                         -- room on the left (level 105 stops him at x 8)
  yt.settle()
  local l = pound("left")
  rf.pass(string.format("22 frozen frames; drops of %d and %d frames at 7-8 px; landing 8-12 then free", r, l))
end)
