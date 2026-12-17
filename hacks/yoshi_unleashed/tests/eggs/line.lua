-- The line (design/pillars.md pillar 7; design/eggs.md "The trail", "The line"): after a walk on flat ground egg k
-- stands 16.5 + 13.75 (k - 1) px behind Yoshi (Yoshi's Island: 12, 22, 32 samples of 1.375 px) on his body row,
-- within 2 px; standing still for 2 s moves no egg; after a hop the eggs flow down the arc and end on the ground,
-- still in order.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function stop()
  local n = 0
  repeat rf.wait(1); n = n + 1; rf.assert(n < 120, "Mario never stopped")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0
end

rf.test("eggs: the line keeps Yoshi's Island's spacing and stays put", function()
  yt.enter()
  for k = 1, 3 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 90)
  stop()
  local yx, yy = yt.yoshi_xy()
  local line = yt.eggs(yt.EGS.line)
  rf.assert_eq(#line, 3, "line eggs")
  for k, e in ipairs(line) do
    rf.assert_eq(e.pos, k, "line positions")
    local want = 16.5 + 13.75 * (k - 1)
    rf.assert(math.abs((yx - e.x) - want) <= 2,
      string.format("egg %d stands %d px behind Yoshi, want %.2f", k, yx - e.x, want))
    rf.assert_eq(e.y, yy + 16, "egg " .. k .. " on Yoshi's body row")
  end
  rf.wait(120)
  for k, e in ipairs(yt.eggs(yt.EGS.line)) do
    rf.assert(e.x == line[k].x and e.y == line[k].y,
      string.format("egg %d moved from (%d,%d) to (%d,%d) while Yoshi stood still", k, line[k].x, line[k].y, e.x, e.y))
  end

  rf.hold({ "right", "b" }, 12)
  rf.hold({ "right" }, 40)
  stop()
  rf.wait(120)
  yx, yy = yt.yoshi_xy()
  local after = yt.eggs(yt.EGS.line)
  rf.assert_eq(#after, 3, "line eggs after the hop")
  local last = yx
  for k, e in ipairs(after) do
    rf.assert_eq(e.y, yy + 16, "egg " .. k .. " back on the ground after the hop")
    rf.assert(e.x < last, string.format("egg %d at x %d is not behind the one before (%d)", k, e.x, last))
    last = e.x
  end
  rf.pass()
end)
