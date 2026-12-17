-- CPU budget (design/backlog.md M0-3; CORE-029 control run): 8 s of chained flutters (the worst-case plain sequence,
-- tests/lib/flutter_worst.lua) cost no lag frame, and the average logic pass stays within 1% of a frame of a control
-- run: the same scene and the same inputs with the hooks' vanilla bytes written back (Yoshi hops instead of kicking).
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")
local budget = require("budget")
local worst = require("flutter_worst")      -- generated: flutter_sim.py --export

local function drive(bits)
  budget.start()
  local kicks = 0
  for i = 1, #bits do
    rf.hold(bits:sub(i, i) == "1" and { "b" } or {}, 1)
    if rf.read("fl_st") == 2 then kicks = kicks + 1 end
  end
  return budget.stop(), kicks
end

rf.test("flutter: chained flutters stay within the CPU budget", function()
  yt.enter()
  local fl, kicks = drive(worst.plain.bits)
  rf.assert(kicks > 200, "the replay kicked only " .. kicks .. " frames")
  rf.wait(60)
  yt.settle()
  yt.vanilla_physics()
  local van = drive(worst.plain.bits)
  yt.settle()
  rf.assert(rf.read("riding_yoshi") ~= 0 and rf.read("player_anim") == 0, "Mario lost Yoshi or control")
  local msg = string.format("flutter avg %.2f%% max %.2f%% lag %d (kicking %d of %d frames); vanilla avg %.2f%% max %.2f%% lag %d",
    fl.avg_pct, fl.max_pct, fl.lag, kicks, #worst.plain.bits, van.avg_pct, van.max_pct, van.lag)
  rf.log(msg)
  rf.assert_eq(fl.lag, 0, "lag frames while fluttering")
  rf.assert(fl.avg_pct - van.avg_pct < 1.0, "the flutter costs more than 1% of a frame")
  rf.pass(msg)
end)
