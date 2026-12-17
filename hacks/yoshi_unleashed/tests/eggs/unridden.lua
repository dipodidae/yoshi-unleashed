-- Eggs belong to Yoshi (design/pitch.md "Egg track", design/eggs.md "Loose eggs"): when Mario gets off (Down+A) the
-- line stays with Yoshi, who stands still, while Mario walks away; when Yoshi is gone the whole line drops (loose).
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

rf.test("eggs: the line follows Yoshi, not Mario; it drops when Yoshi is gone", function()
  yt.enter()
  for k = 1, 2 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 40)
  yt.settle()
  rf.press({ "down", "a" })
  local n = 0
  while rf.read("riding_yoshi") ~= 0 do rf.wait(1); n = n + 1; rf.assert(n < 30, "Down+A did not get Mario off") end
  rf.wait(30)
  rf.hold({ "left" }, 60)
  rf.wait(30)
  local yx = yt.yoshi_xy()
  local mx = rf.read("player_x")
  rf.assert(yx - mx > 48, string.format("Mario is only %d px from Yoshi", yx - mx))
  rf.assert_eq(rf.read("eg_count"), 2, "eggs in the line")
  for k, e in ipairs(yt.eggs(yt.EGS.line)) do
    rf.assert(math.abs(e.x - yx) <= 40, string.format("egg %d at x %d, Yoshi at %d", k, e.x, yx))
  end

  rf.write("spr_status", 0, rf.read("yoshi_slot") - 1)
  rf.wait(4)
  rf.assert_eq(rf.read("eg_count"), 0, "eggs in the line without Yoshi")
  rf.assert_eq(#yt.eggs(yt.EGS.loose), 2, "loose eggs without Yoshi")
  rf.pass()
end)
