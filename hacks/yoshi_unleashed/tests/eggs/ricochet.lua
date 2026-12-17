-- Ricochets (design/pillars.md pillar 9; design/eggs.md "A thrown egg"): in a closed box (solid tiles written into
-- the level's tile buffer) a thrown egg bounces off the ceiling, walls and floor 3 times, turning yellow, red, red,
-- and breaks on its 4th surface into 4 shell pieces.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local SHELL = 3                              -- minor extended sprite: an egg-shell piece

rf.test("eggs: three ricochets change the colour, the fourth surface breaks the egg", function()
  yt.enter()
  rf.assert(yt.feed(), "swallow")
  rf.hold({ "right" }, 50)
  local n = 0
  repeat rf.wait(1); n = n + 1 until rf.read("player_x_speed") == 0 or n > 100
  local yx, yy = yt.yoshi_xy()
  local left, right, top, floor = yx - 32, yx + 112, yy - 48, yy + 32
  for y = top, floor - 16, 16 do yt.block(left, y); yt.block(right, y) end
  for x = left, right, 16 do yt.block(x, top) end

  yt.aim()
  local breaks = rf.read("eg_breaks")
  local slot = yt.throw(yt.yi_angle(2, -1))
  local colours, last = {}, 0
  n = 0
  while yt.is_egg(slot) do
    rf.wait(1); n = n + 1
    rf.assert(n < 100, "the egg is still flying after 100 frames")
    if yt.is_egg(slot) then
      local r = rf.read("spr_1570", slot)
      if r ~= last then colours[r] = rf.read("spr_1528", slot); last = r end
    end
  end
  rf.assert_eq(last, 3, "ricochets before the break")
  rf.assert(colours[1] == 1 and colours[2] == 2 and colours[3] == 2,
    string.format("colours after ricochets 1-3: %s %s %s (want 1 2 2)", tostring(colours[1]), tostring(colours[2]), tostring(colours[3])))
  rf.assert_eq(rf.read("eg_breaks") - breaks, 1, "eggs broken on a surface")
  local pieces = 0
  for i = 0, 11 do if rf.read("minext_num", i) == SHELL then pieces = pieces + 1 end end
  rf.assert_eq(pieces, 4, "shell pieces")
  rf.pass()
end)
