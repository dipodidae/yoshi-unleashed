-- Bounce -> extended flutter (design/pillars.md rule "Bounce"): Yoshi lands on a Goomba at the end of a hover jump
-- with B held; the stomp (BoostMarioSpeed, $7D = -88 with B held) arms an extended flutter, which ends rising at
-- $7D -44 instead of -24 and peaks about 148 px above the stomp (design/flutter_sim.py "bounce": 148.4; a plain
-- flutter would give 90.1, no flutter 83.4); its first kick plays the extended flutter's own sound ($1DF9 $35, the
-- whoop) and puffs a smoke cloud at Yoshi's feet (pillar 5).
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local GOOMBA = 0x0F

rf.test("flutter: a stomp arms the extended flutter", function()
  yt.enter()
  local x, y = rf.read("player_x"), rf.read("player_y")
  local bounce, top, rise = nil, nil, 0
  local snd, puffs = yt.listen_sfx(), yt.listen_puffs()
  local tr = yt.jump(function() return true end, { max = 400, each = function(t, tr)
    snd.t = t or -1
    puffs.t = t or -1
    if t == 100 then yt.spawn(GOOMBA, x, y + 32) end           -- on the ground under Yoshi (feet = player_y + 48)
    if t and t > 100 and not bounce and tr.v[t] <= -80 then bounce = t end
    if bounce and t then
      if not top or tr.h[t] > top then top = tr.h[t] end
      if tr.st[t] == 2 and tr.v[t] < rise then rise = tr.v[t] end
    end
  end })
  rf.assert(bounce, "no stomp bounce after the Goomba was spawned")
  snd:stop()
  puffs:stop()
  local puffed = 0
  for _, p in ipairs(puffs.list) do if p.t >= bounce then puffed = puffed + 1 end end
  local cue = snd:count(0, 0x35, bounce, 9999)
  local gain = top - tr.h[bounce]
  local msg = string.format("stomp on frame %d at %d px, then %d px higher, fastest rise in the flutter $7D %d, cue %d",
    bounce, tr.h[bounce], gain, rise, cue)
  rf.log(msg)
  rf.assert(rise <= -40, "the flutter after the stomp is not extended (fastest kick rise $7D " .. rise .. ", -44 expected)")
  rf.assert(gain >= 140, "extended flutter rose " .. gain .. " px above the stomp, sim 148.4")
  rf.assert_eq(cue, 1, "the extended flutter's own sound ($1DF9 $35, the whoop)")
  rf.assert_eq(puffed, 1, "puffs at Yoshi's feet for the extended flutter (pillar 5)")
  rf.pass(msg)
end)
