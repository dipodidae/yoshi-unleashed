-- No pound when it should not start (design/pillars.md pillar 12, rule "Who"; design/pound.md "Trigger"): with a key
-- in Yoshi's mouth, or with an egg aimed, 20 frames of Down in the air start nothing; the Down that cancels an aim in
-- the air (8 frames, design/eggs.md) does not run on into a pound while it stays held, and a fresh Down after it does.
-- Losing Yoshi mid-flip (his status cleared) ends the pound at once (`pd_ends` = ride) and vanilla gravity takes Mario.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

rf.test("pound: not with a full mouth or an aim; losing Yoshi ends it", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.settle()
  local started = rf.read("pd_started")

  local yx, yy = yt.yoshi_xy()                     -- a key in his mouth (tongued: it stays there, vanilla)
  local key = yt.spawn(0x80, yx + 28, yy + 16)
  rf.wait(2)
  rf.press({ "y" })
  local n = 0
  while rf.read("yoshi_swallow_timer") == 0 do rf.wait(1); n = n + 1; rf.assert(n < 60, "the key never got into his mouth") end
  rf.wait(10)
  yt.hop(12, 4)
  rf.assert(yt.hold_until_pound({ "down" }, 20) == nil, "a pound with a key in Yoshi's mouth")
  yt.settle()
  rf.press({ "y" })                                -- spit it out
  n = 0
  while rf.read("yoshi_swallow_timer") ~= 0 do rf.wait(1); n = n + 1; rf.assert(n < 60, "the key stayed in his mouth") end
  rf.write("spr_status", 0, key)
  rf.wait(20)

  rf.assert(yt.feed(), "swallow")                  -- an egg aimed: Down in the air cancels the aim, no pound
  yt.settle()
  yt.aim()
  yt.hop(20, 0)                                    -- a high jump: the cancel and a fresh Down fit before the landing
  rf.assert(yt.hold_until_pound({ "down" }, 12) == nil, "a pound while aiming (or right after Down cancelled it)")
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "Down held 8 frames did not cancel the aim")
  rf.hold({}, 1)                                   -- a fresh Down: the pound
  rf.assert_eq(yt.hold_until_pound({ "down" }, 12), 8, "a fresh Down after the aim's cancel did not start a pound")
  yt.pound_over()
  rf.assert_eq((rf.read("pd_started") - started) & 0xFF, 1, "pounds started in all")
  yt.settle()

  yt.hop(12, 4)                                    -- Yoshi gone mid-flip: the pound ends, gravity takes Mario
  rf.assert_eq(yt.hold_until_pound({ "down" }, 12), 8, "no pound")
  rf.hold({}, 4)
  rf.assert(rf.read("pd_state") ~= 0, "the pound ended before Yoshi went")
  rf.write("spr_status", 0, rf.read("yoshi_slot") - 1)
  local y0 = rf.read("player_y")
  rf.hold({}, 3)
  rf.assert_eq(rf.read("pd_state"), 0, "the pound went on without Yoshi")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.ride, "how the pound ended without Yoshi")
  rf.hold({}, 6)
  rf.assert(rf.read("player_y") > y0, "Mario did not fall once Yoshi was gone")
  rf.pass()
end)
