-- The knock (design/eggs.md "Aiming and throwing", design/sfx.md $1DFC $3D): an A press on Yoshi that can bring no
-- egg up plays a soft knock and nothing else: with the tongue on its way or out, or a key in Yoshi's mouth (an egg in
-- the line each time; Koopas and shells no longer stay in his mouth, E-13, but a key does), and in the recovery after
-- throwing the last egg. An A press that brings an egg up plays the egg-up chirp ($1DFC $38) and no
-- knock. (No egg at all: tests/eggs/buttons.lua.)
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local KNOCK, UP = 0x3D, 0x38

-- press A once (frame 0) and listen for 4 frames; returns the knocks and chirps heard
local function press_a()
  local snd = yt.listen_sfx()
  snd.t = 0
  rf.hold({ "a" }, 1)
  rf.wait(4)
  snd:stop()
  return snd:count(3, KNOCK, 0, 0), snd:count(3, UP, 0, 0)
end

rf.test("eggs: A that brings no egg up knocks", function()
  yt.enter()
  rf.assert(yt.feed(), "swallow")
  yt.settle()
  local yslot = rf.read("yoshi_slot") - 1

  rf.press({ "y" }, 1, 2)                          -- the tongue is on its way (6 frames from Y to the tongue)
  rf.assert(rf.read("yoshi_start_eat_timer") ~= 0 or rf.read("spr_1594", yslot) ~= 0, "the tongue is not coming")
  local knocks, ups = press_a()
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "A with the tongue out started an aim")
  rf.assert(knocks == 1 and ups == 0, string.format("A with the tongue out: %d knocks, %d chirps", knocks, ups))
  local n = 0
  while rf.read("yoshi_start_eat_timer") ~= 0 or rf.read("spr_1594", yslot) ~= 0 do
    rf.wait(1); n = n + 1; rf.assert(n < 60, "the tongue never came in")
  end
  rf.wait(2)

  local yx, yy = yt.yoshi_xy()                     -- a key in his mouth (tongued: it stays there, vanilla)
  local key = yt.spawn(0x80, yx + 28, yy + 16)
  rf.wait(2)
  rf.press({ "y" })
  n = 0
  while rf.read("yoshi_swallow_timer") == 0 do rf.wait(1); n = n + 1; rf.assert(n < 60, "the key never got into his mouth") end
  rf.wait(2)
  knocks, ups = press_a()
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "A with a key in his mouth started an aim")
  rf.assert(knocks == 1 and ups == 0, string.format("A with a key in his mouth: %d knocks, %d chirps", knocks, ups))
  rf.press({ "y" })                                -- spit it out
  n = 0
  while rf.read("yoshi_swallow_timer") ~= 0 do rf.wait(1); n = n + 1; rf.assert(n < 60, "the key stayed in his mouth") end
  rf.write("spr_status", 0, key)
  rf.wait(20)

  knocks, ups = press_a()                          -- the egg comes up: the chirp, no knock
  rf.assert(rf.read("eg_aim") ~= yt.EGA.idle, "A with the tongue in brought no egg up")
  rf.assert(knocks == 0 and ups == 1, string.format("A that brings the egg up: %d knocks, %d chirps", knocks, ups))
  n = 0
  while rf.read("eg_aim") ~= yt.EGA.aim do rf.wait(1); n = n + 1; rf.assert(n < 12, "no aim") end
  yt.throw()                                       -- the last egg: RECOVER with an empty line
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.recover, "not in the recovery after the throw")
  rf.assert_eq(rf.read("eg_count"), 0, "eggs left in the line")
  knocks, ups = press_a()
  rf.assert(knocks == 1 and ups == 0, string.format("A in the recovery with no egg left: %d knocks, %d chirps", knocks, ups))
  rf.pass()
end)
