-- Blocks and items (design/pillars.md pillar 11; design/eggs.md "Blocks and items"): a thrown egg hits ? blocks
-- from the side and from below as a kicked shell or a thrown item does (vanilla's block code: a coin ? block gives
-- its coin and turns used, a ? block lets its mushroom out); it takes the coin tiles it flies through; it catches the
-- first item it touches (a fire flower: small Mario turns fire) and breaks. Blocks are written into the level's tile
-- buffer (SMW-033), so only collision sees them.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local COIN_BLOCK, MUSHROOM_BLOCK, USED, COIN, AIR = 0x124, 0x11F, 0x132, 0x02B, 0x025
local FLOWER = 0x75

local function stop()
  local n = 0
  repeat rf.wait(1); n = n + 1; rf.assert(n < 120, "Mario never stopped")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0
end

-- throw the next egg at level point (x, y); wait for it to be gone: it breaks, or SubOffScreen erases it past the
-- screen's side or 224 px above it (design/eggs.md "A flight ends"; after a block the egg can climb the open sky)
local function throw_at(x, y)
  yt.aim()
  local rx, ry = yt.release_centre()
  local slot = yt.throw(yt.yi_angle(x - rx, y - ry))
  local n = 0
  while yt.is_egg(slot) and rf.read("spr_c2", slot) == yt.EGS.thrown do
    rf.wait(1); n = n + 1; rf.assert(n < 90, "the egg flew for 90 frames")
  end
  rf.wait(20)
end

rf.test("eggs: blocks, coin tiles and items", function()
  yt.enter()
  for k = 1, 5 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 30)
  stop()
  local yx, yy = yt.yoshi_xy()
  local function grid(v) return v // 16 * 16 end  -- a block covers its 16 px grid cell

  local bx, by = grid(yx + 96), grid(yy)     -- a coin ? block at the egg's height: hit from the side
  yt.block(bx, by, COIN_BLOCK)
  local coins = rf.read("coins")
  throw_at(bx + 8, by + 8)
  rf.assert_eq(yt.tile(bx, by), USED, "the coin ? block after the egg")
  rf.assert_eq(rf.read("coins") - coins, 1, "coins from the ? block")
  yt.block(bx, by, AIR)

  bx, by = grid(yx + 48), grid(yy - 64)      -- a ? block above: hit from below, its mushroom comes out
  yt.block(bx, by, MUSHROOM_BLOCK)
  throw_at(bx + 8, by + 15)
  rf.assert_eq(yt.tile(bx, by), USED, "the mushroom ? block after the egg")
  local mush = false
  for i = 0, 21 do if rf.read("spr_status", i) ~= 0 and rf.read("spr_num", i) == 0x74 then mush = true end end
  rf.assert(mush, "no mushroom out of the ? block")
  for i = 0, 21 do if rf.read("spr_num", i) == 0x74 then rf.write("spr_status", 0, i) end end

  coins = rf.read("coins")                   -- three coin tiles in a level line from the mouth
  for k = 0, 2 do yt.block(yx + 48 + 16 * k, yy + 8, COIN) end   -- the row the egg's centre flies along
  throw_at(yx + 200, yy + 8)
  rf.wait(10)
  rf.assert_eq(rf.read("coins") - coins, 3, "coins taken by the egg")
  for k = 0, 2 do rf.assert_eq(yt.tile(yx + 48 + 16 * k, yy + 8), AIR, "coin tile " .. k + 1 .. " after the egg") end

  rf.assert_eq(rf.read("powerup"), 0, "Mario starts small")
  local f = yt.spawn(FLOWER, yx + 72, yy + 16)
  rf.wait(4)
  throw_at(yx + 80, yy + 24)
  rf.wait(60)
  rf.assert(rf.read("spr_status", f) == 0 or rf.read("spr_num", f) ~= FLOWER, "the flower is still there")
  rf.assert_eq(rf.read("powerup"), 3, "Mario's power-up after the egg caught the flower (fire)")
  rf.pass()
end)
