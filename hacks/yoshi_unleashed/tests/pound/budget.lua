-- CPU budget (design/pound.md "Budget, VRAM, ROM"; CORE-029 control run): six chained ground pounds (a hop, Down
-- until the pound, the flip, the hang, the drop with its sparkles, the impact with its dust and shake, the landing)
-- cost no lag frame, and the average logic pass stays within 1% of a frame of a control run: the same scene and the
-- same inputs with the hooks' vanilla bytes written back (Yoshi just hops). Then the worst frames: a drop onto four
-- Goombas (four kills on one frame, their puffs, the hitstop, the impact) cost no lag frame and no logic pass above
-- 80% of a frame.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")
local budget = require("budget")

local POUNDS, CYCLE = 6, 100        -- frames a cycle: hop 12, 4 in the air, Down 10, then the pound and a rest

local function script()
  local s = {}
  for _ = 1, POUNDS do
    for f = 1, CYCLE do
      s[#s + 1] = f <= 12 and { "b" } or (f > 16 and f <= 26) and { "down" } or {}
    end
  end
  return s
end

local function drive(s)
  local started = rf.read("pd_started")
  budget.start()
  for _, b in ipairs(s) do rf.hold(b, 1) end
  local r = budget.stop()
  return r, (rf.read("pd_started") - started) & 0xFF
end

rf.test("pound: chained pounds and a four-Goomba crush stay within the CPU budget", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.still()
  local s = script()
  local pd, pounds = drive(s)
  rf.assert_eq(pounds, POUNDS, "pounds in the chained run")
  yt.still()

  local y0 = rf.read("player_y")                     -- the worst frames: four Goombas under the drop
  local kills0 = rf.read("pd_kills")
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  local n = 0
  repeat rf.hold({}, 1); n = n + 1; rf.assert(n < 40, "no drop")
  until rf.read("pd_state") == yt.PDS.hang and rf.read("pd_timer") == 0
  local yx = yt.yoshi_xy()
  for k = 0, 3 do yt.spawn(yt.GOOMBA, yx - 6 + 4 * k, y0 + 32) end
  budget.start()
  yt.pound_over()
  rf.wait(30)
  local crush = budget.stop()
  rf.assert_eq((rf.read("pd_kills") - kills0) & 0xFF, 4, "Goombas crushed")
  rf.wait(60)                                        -- puffs and score sprites gone
  yt.still()

  yt.vanilla_physics()                               -- the control: the same inputs, no pound
  local van, vpounds = drive(s)
  rf.assert_eq(vpounds, 0, "pounds in the control run")
  yt.still()
  rf.assert(rf.read("riding_yoshi") ~= 0 and rf.read("player_anim") == 0, "Mario lost Yoshi or control")
  local msg = string.format(
    "pounds avg %.2f%% max %.2f%% lag %d; crush max %.2f%% lag %d; vanilla avg %.2f%% max %.2f%% lag %d",
    pd.avg_pct, pd.max_pct, pd.lag, crush.max_pct, crush.lag, van.avg_pct, van.max_pct, van.lag)
  rf.log(msg)
  rf.assert_eq(pd.lag, 0, "lag frames in the chained pounds")
  rf.assert(pd.avg_pct - van.avg_pct < 1.0, "the pound costs more than 1% of a frame on average")
  rf.assert_eq(crush.lag, 0, "lag frames in the crush")
  rf.assert(crush.max_pct < 80, "a logic pass above 80% of a frame in the crush")
  rf.pass(msg)
end)
