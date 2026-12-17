-- CPU budget (design/eggs.md "Budget, VRAM, ROM"; CORE-029 control run): 8 s of walking and hopping with six eggs
-- in the line cost no lag frame, and the average logic pass stays within 3% of a frame of a control run: the same
-- snapshot and inputs with the egg sprites erased (measured 2.0%, E-2).
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")
local budget = require("budget")

local function drive()
  budget.start()
  for i = 1, 480 do
    local b = { "right" }
    if i % 60 < 16 then b[#b + 1] = "b" end
    rf.hold(b, 1)
  end
  return budget.stop()
end

rf.test("eggs: six eggs following Yoshi stay within the CPU budget", function()
  yt.enter()
  for k = 1, 6 do rf.assert(yt.feed(), "swallow " .. k) end
  local snap = rf.snapshot()
  local eg = drive()
  rf.assert_eq(rf.read("eg_count"), 6, "eggs in the line after the run")
  rf.restore(snap)
  for _, e in ipairs(yt.eggs()) do rf.write("spr_status", 0, e.slot) end
  rf.write("eg_count", 0)
  local ctl = drive()
  local msg = string.format("6 eggs avg %.2f%% max %.2f%% lag %d; no eggs avg %.2f%% max %.2f%% lag %d",
    eg.avg_pct, eg.max_pct, eg.lag, ctl.avg_pct, ctl.max_pct, ctl.lag)
  rf.log(msg)
  rf.assert_eq(eg.lag, 0, "lag frames with six eggs")
  rf.assert(eg.avg_pct - ctl.avg_pct < 3.0, "six eggs cost 3% of a frame or more")
  rf.pass(msg)
end)
