-- Crush, don't bounce (design/pillars.md pillar 15, rules "Crush", "Bounce"; design/pound.md "What the drop hits"):
-- two Goombas on the ground under the drop both die in it (vanilla's Yoshi stomp kill: status 4, the puff) while
-- Mario's Y never goes up: no bounce, he lands on the ground behind them; the combo counts 2 stomps, and the game holds
-- 3 frames after the crush (the stack dies on one frame, then the hold: Mario's Y stands still in the drop). A Spiny
-- there (it cannot be jumped on) bounces him up instead and ends the pound; it lives.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local SPINY = 0x13

rf.test("pound: the drop crushes a Goomba stack without a bounce; a Spiny bounces it", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.still()
  local y0 = rf.read("player_y")                     -- standing: Yoshi's feet on the ground at y0 + 48
  local kills0 = rf.read("pd_kills")

  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  local n = 0
  repeat rf.hold({}, 1); n = n + 1; rf.assert(n < 40, "no drop")
  until rf.read("pd_state") == yt.PDS.hang and rf.read("pd_timer") == 0
  local yx = yt.yoshi_xy()                           -- frozen in the pound: no sideways drift from here
  local g1 = yt.spawn(yt.GOOMBA, yx, y0 + 32)
  local g2 = yt.spawn(yt.GOOMBA, yx + 2, y0 + 32)
  local y, up, still, combo = rf.read("player_y"), 0, 0, 0
  for _ = 1, 80 do
    rf.hold({}, 1)
    local ny = rf.read("player_y")
    if ny < y then up = up + 1 end
    if ny == y and rf.read("player_in_air") ~= 0 then still = still + 1 end
    if rf.read("stomp_count") > combo then combo = rf.read("stomp_count") end
    y = ny
    if rf.read("player_in_air") == 0 then break end
  end
  rf.assert_eq(rf.read("player_in_air"), 0, "the drop never landed")
  rf.assert_eq(up, 0, "Mario went up in the drop (a bounce)")
  rf.assert_eq(rf.read("player_y"), y0, "the drop did not land on the ground under the Goombas")
  rf.assert_eq((rf.read("pd_kills") - kills0) & 0xFF, 2, "Goombas crushed")
  for _, g in ipairs({ g1, g2 }) do
    local st = rf.read("spr_status", g)
    rf.assert(st == 4 or st == 0, "a Goomba survived the drop (status " .. st .. ")")
  end
  rf.assert_eq(combo, 2, "stomp combo in the drop")
  rf.assert(still >= 3, "the game held only " .. still .. " drop frames after the crush (3)")
  yt.pound_over()
  yt.still()

  yt.hop(12, 4)                                      -- a Spiny: a bounce, the pound over
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no second pound")
  n = 0
  repeat rf.hold({}, 1); n = n + 1; rf.assert(n < 40, "no drop")
  until rf.read("pd_state") == yt.PDS.hang and rf.read("pd_timer") == 0
  local s = yt.spawn(SPINY, yt.yoshi_xy(), y0 + 32)
  local bounced
  for f = 1, 60 do
    rf.hold({}, 1)
    if yt.s8(rf.read("player_y_speed")) < 0 then bounced = f; break end
  end
  rf.assert(bounced, "the Spiny did not bounce the drop")
  rf.assert_eq(rf.read("pd_state"), 0, "the bounce did not end the pound")
  rf.assert_eq(rf.read("pd_ends"), yt.PDE.bounce, "how the pound ended on the Spiny")
  rf.assert_eq(rf.read("spr_status", s), 8, "the Spiny died")
  rf.pass(string.format("2 Goombas crushed, combo %d, %d held frames, no bounce; the Spiny bounced it", combo, still))
end)
