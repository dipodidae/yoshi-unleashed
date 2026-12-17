-- The line's hop (design/eggs.md "The line"): while Mario rides Yoshi along flat ground the line eggs are drawn up to
-- 2 px higher in a 16-frame hop, each position 4 frames behind the one in front; standing still they all sit on the
-- ground. Drawing only: the eggs' own Y never changes on flat ground.
-- @timeout 90
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function drawn_ys()
  local ys = {}
  for _, t in ipairs(yt.oam_tiles(rf.read("eg_gfx_tile"), 1)) do ys[#ys + 1] = t.y end
  return ys
end

rf.test("eggs: the line hops while Yoshi walks, and sits still when he stands", function()
  yt.enter()
  for k = 1, 4 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 60)                         -- the line strung out on the flat ground of level 105
  local lo, hi, waves, ground = 999, -1, 0, nil
  for _ = 1, 16 do
    rf.hold({ "right" }, 1)
    local ys = drawn_ys()
    rf.assert_eq(#ys, 4, "eggs drawn while walking")
    local flo, fhi = 999, -1
    for _, y in ipairs(ys) do flo = math.min(flo, y); fhi = math.max(fhi, y) end
    if fhi > flo then waves = waves + 1 end         -- the eggs at different heights in one frame: a wave
    lo, hi = math.min(lo, flo), math.max(hi, fhi)
    for _, e in ipairs(yt.eggs(yt.EGS.line)) do
      local _, ey = yt.sprite_xy(e.slot)
      ground = ground or ey
      rf.assert_eq(ey, ground, "a line egg's own Y while walking on flat ground")
    end
  end
  rf.assert_eq(hi - lo, 2, "the hop's height over 16 frames")
  rf.assert(waves >= 8, "frames with the eggs at different heights: " .. waves)
  yt.settle()
  rf.wait(20)
  local ys = drawn_ys()
  for _, y in ipairs(ys) do rf.assert_eq(y, ys[1], "an egg off the ground with Yoshi standing") end
  rf.pass()
end)
