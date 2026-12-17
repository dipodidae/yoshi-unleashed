-- CPU budget while throwing (design/eggs.md "Budget, VRAM, ROM"): six eggs thrown one after another at six Goombas
-- (each flight checks every sprite slot for a hit) cost no lag frame and no logic pass above 80% of a frame.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")
local budget = require("budget")

rf.test("eggs: throwing six eggs at six Goombas stays within the CPU budget", function()
  yt.enter()
  for k = 1, 6 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 30)
  yt.settle()
  local yx, yy = yt.yoshi_xy()
  for k = 1, 6 do yt.spawn(yt.GOOMBA, yx + 72 + 20 * k, yy + 16) end
  local hits = rf.read("eg_hits")
  budget.start()
  for _ = 1, 6 do
    yt.aim()
    local _, ry = yt.release_centre()
    yt.throw(yt.yi_angle(80, yy + 24 - ry))
    rf.wait(24)
  end
  rf.wait(30)
  local r = budget.stop()
  local msg = string.format("throwing: avg %.2f%% max %.2f%% lag %d; %d Goombas hit", r.avg_pct, r.max_pct, r.lag,
    rf.read("eg_hits") - hits)
  rf.log(msg)
  rf.assert_eq(r.lag, 0, "lag frames while throwing")
  rf.assert(r.max_pct < 80, "a logic pass above 80% of a frame")
  rf.assert(rf.read("eg_hits") - hits >= 4, "the eggs hit fewer than 4 Goombas: the scene is not the worst case")
  rf.pass(msg)
end)
