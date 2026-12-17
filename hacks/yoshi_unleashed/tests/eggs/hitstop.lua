-- Hitstop (design/eggs.md "A thrown egg", TASTE.md "Impact"): an egg's kill freezes the game for 3 frames, with
-- the sprites ($9D) and the player routine ($13FB) held (Mario moves on none of them, right held), and lets go of
-- both after; a red egg's kill also shakes the ground (vanilla's 2 px shake, $1887); an A press made during the
-- freeze is not lost: the next egg comes up on the first free frame. A kill past the screen's edge freezes nothing.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function stop()
  local n = 0
  repeat rf.wait(1); n = n + 1; rf.assert(n < 120, "Mario never stopped")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0
end

-- throw the held egg (colour c) at a Goomba dx px ahead; returns once the Goomba is hit (the hit frame)
local function hit(c, dx)
  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + dx, yy + 16)
  local held = yt.aim()
  rf.write("spr_1528", c, held)
  local rx, ry = yt.release_centre()
  yt.throw(yt.yi_angle(yx + dx + 8 - 4 - rx, yy + 16 + 8 - ry))
  local n = 0
  while rf.read("spr_status", g) ~= 2 do rf.wait(1); n = n + 1; rf.assert(n < 60, "the egg never hit the Goomba") end
end

-- the sprites held ($9D); $13FB is the player routine's (Yoshi clears it again in each sprite loop, so it reads 0 at
-- the end of a frame: Mario standing still with right held is what shows it)
local function held() return rf.read("sprite_lock") ~= 0 end

rf.test("eggs: a kill freezes the game 3 frames; a red kill shakes; A in the freeze waits", function()
  yt.enter()
  for k = 1, 5 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 30)
  stop()

  hit(0, 96)                                       -- green: the freeze, no shake
  rf.assert(held(), "the hit frame does not hold the game")
  rf.assert_eq(rf.read("screen_shake_timer"), 0, "a green egg's kill shook the ground")
  local x0, frozen = rf.read("player_x"), 0
  for _ = 1, 8 do
    rf.hold({ "right" }, 1)
    if held() then
      frozen = frozen + 1
      rf.assert_eq(rf.read("player_x"), x0, "Mario moved in the freeze")
    end
  end
  rf.assert_eq(frozen, 3, "frozen frames after the hit")
  rf.assert(rf.read("sprite_lock") == 0 and rf.read("player_frozen") == 0, "the freeze did not let go")
  rf.assert_eq(rf.read("eg_hitstop"), 0, "hitstop frames left after the freeze")
  rf.assert(rf.read("player_x") ~= x0, "Mario did not walk on after the freeze")
  rf.wait(30)
  stop()

  hit(2, 96)                                       -- red: the freeze and the shake
  rf.assert(held(), "the red hit does not hold the game")
  rf.assert(rf.read("screen_shake_timer") > 0, "a red egg's kill did not shake the ground")
  rf.wait(40)

  local cam = rf.read("layer1_x")                  -- far enough that the throw's recovery is over at the hit
  local yx = yt.yoshi_xy()
  hit(0, cam + 228 - yx)
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "the aim did not end before the hit")
  rf.wait(1)
  rf.assert(held(), "no freeze for the far hit")
  rf.hold({ "a" }, 1)                              -- A in the freeze
  local n = 0
  while rf.read("eg_aim") == yt.EGA.idle do
    rf.wait(1); n = n + 1; rf.assert(n < 6, "the A press in the freeze was lost")
  end
  rf.assert(not held(), "the next egg came up while frozen")
  rf.hold({ "y" }, 1)                              -- put it back
  rf.wait(20)

  cam, yx = rf.read("layer1_x"), yt.yoshi_xy()     -- past the screen's right edge: the kill, no freeze
  hit(0, cam + 300 - yx)
  rf.assert(not held() and rf.read("eg_hitstop") == 0, "a kill past the screen's edge froze the game")
  rf.wait(30)

  rf.pass()
end)
