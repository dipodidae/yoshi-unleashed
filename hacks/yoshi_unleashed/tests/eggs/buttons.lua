-- The A button on Yoshi (design/pillars.md pillar 8, "Egg rules" Buttons): with no eggs A does nothing but a soft
-- knock ($1DFC $3D, once per press; Mario stays on, no aim); A held in the air does not count as B (no flutter, while B held does flutter); off Yoshi A is vanilla's
-- spin jump. Down+A gets off: tests/eggs/unridden.lua.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function flutters_with(button)
  yt.settle()
  local c0 = rf.read("fl_count")
  rf.hold({ "b" }, 1)
  rf.hold({ button }, 70)
  local n = 0
  repeat rf.wait(1); n = n + 1 until rf.read("player_in_air") == 0 or n > 120
  return rf.read("fl_count") - c0
end

rf.test("eggs: A on Yoshi is only the egg button", function()
  yt.enter()
  local snd = yt.listen_sfx()
  local t = 0
  for _ = 1, 3 do
    snd.t = t
    rf.press({ "a" }, 1, 10)
    t = t + 1
  end
  snd:stop()
  rf.assert(rf.read("riding_yoshi") ~= 0, "A got Mario off Yoshi")
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "A with no eggs started an aim")
  rf.assert_eq(snd:count(3, 0x3D, 0, t), 3, "knocks for 3 A presses with no eggs")
  rf.assert_eq(flutters_with("a"), 0, "flutters with A held")
  rf.assert_eq(flutters_with("b"), 1, "flutters with B held (the control)")
  rf.hold({ "right" }, 60)                  -- away from the level's left edge (Mario stops at x 8)
  yt.settle()
  rf.press({ "down", "a" })
  rf.hold({ "left" }, 40)                   -- walk away, or the hop lands Mario back on Yoshi (vanilla)
  rf.assert_eq(rf.read("riding_yoshi"), 0, "Down+A did not get Mario off")
  yt.settle()
  rf.hold({ "a" }, 1)
  rf.wait(2)
  rf.assert(rf.read("spin_jump") ~= 0, "A off Yoshi is not a spin jump")
  rf.pass()
end)
