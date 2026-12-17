-- Hits and prizes (design/pillars.md pillar 9; design/eggs.md "A thrown egg"): a thrown egg kills the first enemy it
-- touches like a star kill (status 2, falling, 200 points) and breaks; a green egg gives nothing, a yellow one a
-- coin that pops out of the enemy (a spinning coin, as from a ? block), a red one 2 bonus stars with their twinkle
-- ($1DFC $3A, design/sfx.md) and a burst of 4 spin-jump stars (extended sprite $10); only the red one has those.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function stop()
  local n = 0
  repeat rf.wait(1); n = n + 1; rf.assert(n < 120, "Mario never stopped")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0
end

local function shoot(colour)
  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + 96, yy + 16)
  local held = yt.aim()
  rf.write("spr_1528", colour, held)
  local rx, ry = yt.release_centre()
  local angle = yt.yi_angle(yx + 96 + 8 - 4 - rx, yy + 16 + 8 - ry)
  local coins, stars, hits = rf.read("coins"), rf.read("bonus_stars") & 0xFF, rf.read("eg_hits")
  local snd = yt.listen_sfx()
  local slot = yt.throw(angle)
  local n = 0
  while rf.read("spr_status", g) ~= 2 do rf.wait(1); n = n + 1; rf.assert(n < 40, "the egg never hit the Goomba") end
  rf.assert(not yt.is_egg(slot), "the egg did not break on the Goomba")
  rf.assert_eq(rf.read("eg_hits") - hits, 1, "hits")
  local pops, burst = 0, 0
  for i = 0, 3 do if rf.read("coin_spr_num", i) ~= 0 then pops = pops + 1 end end
  for i = 0, 9 do if rf.read("ext_spr_num", i) == 0x10 then burst = burst + 1 end end
  rf.wait(10)
  snd:stop()
  local got = { coins = rf.read("coins") - coins, stars = (rf.read("bonus_stars") & 0xFF) - stars,
    twinkles = snd:count(3, 0x3A, -1, 0), pops = pops, burst = burst }
  rf.wait(30)
  return got
end

rf.test("eggs: a thrown egg kills an enemy and pays by its colour", function()
  yt.enter()
  for k = 1, 3 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 30)
  stop()
  local green = shoot(0)
  rf.assert(green.coins == 0 and green.stars == 0, string.format("a green egg paid %d coins, %d stars", green.coins, green.stars))
  local yellow = shoot(1)
  rf.assert(yellow.coins == 1 and yellow.stars == 0, string.format("a yellow egg paid %d coins, %d stars", yellow.coins, yellow.stars))
  local red = shoot(2)
  rf.assert(red.coins == 0 and red.stars == 2, string.format("a red egg paid %d coins, %d stars", red.coins, red.stars))
  rf.assert_eq(green.twinkles + yellow.twinkles, 0, "the stars' twinkle for a green or yellow egg")
  rf.assert_eq(red.twinkles, 1, "the stars' twinkle for the red egg")
  rf.assert_eq(yellow.pops, 1, "spinning coins out of the yellow egg's hit")
  rf.assert_eq(green.pops + red.pops, 0, "spinning coins out of a green or red egg's hit")
  rf.assert_eq(red.burst, 4, "spin-jump stars out of the red egg's hit")
  rf.assert_eq(green.burst + yellow.burst, 0, "spin-jump stars out of a green or yellow egg's hit")
  rf.pass()
end)
