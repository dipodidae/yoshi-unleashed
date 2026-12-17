-- Carried eggs (design/pillars.md pillar 10; design/eggs.md "Carried eggs"): through a pipe (a sublevel exit) the
-- line comes along with Yoshi in order and colour, and keeps following him; when Mario dies the eggs are lost: the
-- next time he enters a level on Yoshi there are none.
-- @timeout 200
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function colours()
  local t = {}
  for _, e in ipairs(yt.eggs(yt.EGS.line)) do t[#t + 1] = e.colour end
  return table.concat(t, " ")
end

rf.test("eggs: the line comes along through a pipe; a death loses it", function()
  yt.enter()
  for k = 1, 3 do rf.assert(yt.feed(), "swallow " .. k) end
  local line = yt.eggs(yt.EGS.line)
  rf.write("spr_1528", 1, line[2].slot)      -- yellow second, red third
  rf.write("spr_1528", 2, line[3].slot)
  rf.wait(2)
  rf.assert_eq(rf.read("eg_save_n"), 3, "eggs saved for the next room")
  rf.smw.warp(yt.LEVEL)
  yt.settle()
  rf.assert(rf.read("riding_yoshi") ~= 0, "Mario lost Yoshi in the pipe")
  rf.assert_eq(rf.read("eg_count"), 3, "eggs in the line after the pipe")
  rf.assert_eq(colours(), "0 1 2", "colours by line position after the pipe")
  rf.hold({ "right" }, 80)
  yt.settle()
  local yx = yt.yoshi_xy()
  local last = yx
  for k, e in ipairs(yt.eggs(yt.EGS.line)) do         -- in order behind him; the strict spacing is tests/eggs/line.lua
    local want = 16.5 + 13.75 * (k - 1)                -- (this walk crosses a stretch where $72 reads "falling")
    rf.assert(e.x < last and math.abs((yx - e.x) - want) <= 4,
      string.format("egg %d stands %d px behind Yoshi after the pipe (want %.1f)", k, yx - e.x, want))
    last = e.x
  end

  rf.write("timer_hundreds", 0)              -- time up: Mario dies with three eggs
  rf.write("timer_tens", 0)
  rf.write("timer_ones", 1)
  local n = 0
  while rf.read("player_anim") ~= 9 do rf.wait(1); n = n + 1; rf.assert(n < 120, "Mario did not die") end
  rf.wait(2)
  rf.assert_eq(rf.read("eg_save_n"), 0, "eggs saved after the death")
  n = 0
  while rf.read("game_mode") ~= rf.smw.GM_OVERWORLD do rf.wait(1); n = n + 1; rf.assert(n < 900, "no overworld after the death") end
  rf.wait(30)
  rf.write("sublevel_count", 0)
  rf.write("overworld_layer1_tile", 0)
  rf.write("carry_yoshi", 1)                 -- the death lost Yoshi; bring a new one, as a map tile's entry would
  rf.write("yoshi_color", yt.GREEN)          -- from a saved Yoshi (OWPU_EnterLevel, bank_04.asm:1806-1809)
  rf.write("riding_yoshi", 0)
  rf.write("game_mode", rf.smw.GM_FADE_TO_LEVEL)  -- as rf.smw.enter_from_overworld does from the map
  n = 0
  while rf.read("game_mode") ~= rf.smw.GM_LEVEL do rf.wait(1); n = n + 1; rf.assert(n < 900, "the level did not load") end
  yt.settle()
  rf.assert(rf.read("riding_yoshi") ~= 0, "no Yoshi after the death")
  rf.wait(30)
  rf.assert_eq(rf.read("eg_count"), 0, "eggs in the line after the death")
  rf.assert_eq(#yt.eggs(), 0, "egg sprites after the death")
  rf.pass()
end)
