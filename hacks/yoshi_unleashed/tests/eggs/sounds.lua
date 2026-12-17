-- Egg sounds (design/sfx.md; our MML in music/): A brings the egg up with its chirp ($1DFC $38); Y puts it back with
-- the chirp turned over ($1DFC $3B); the cursor ticks ($1DF9 $2F) while it sweeps; the throw whooshes ($1DF9 $30);
-- the ricochets ping higher each time ($1DF9 $31, $32, $33); the 4th surface breaks it ($1DFC $39). The
-- test sees each ID written to the APU port (tests/lib/yoshitest.lua yt.listen_sfx). The build compiles every SFX
-- (SMW-051).
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local P0, P3 = 0, 3                          -- APU port 0 = $1DF9, port 3 = $1DFC

rf.test("eggs: up, tick, throw, ricochet and break sounds", function()
  yt.enter()
  rf.assert(yt.feed(), "swallow")
  rf.hold({ "right" }, 50)
  yt.settle()
  local yx, yy = yt.yoshi_xy()
  for y = yy - 64, yy + 16, 16 do yt.block(yx - 48, y); yt.block(yx + 112, y) end   -- a closed box
  for x = yx - 48, yx + 112, 16 do yt.block(x, yy - 64) end
  local rec = yt.listen_sfx()
  local t = 0
  local function step(btn, n) for _ = 1, n do rec.t = t; rf.hold(btn, 1); t = t + 1 end end
  step({ "a" }, 1)
  step({}, 12)
  rf.assert_eq(rec:count(P3, 0x38, 0, 3), 1, "the egg-up chirp on the press")
  local tc = t
  step({ "y" }, 1)
  step({}, 3)
  rf.assert_eq(rec:count(P3, 0x3B, tc, t), 1, "the chirp turned over when Y cancels")
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "Y did not cancel the aim")
  step({}, 20)
  local ta = t
  step({ "a" }, 1)
  step({}, 3)
  rf.assert_eq(rec:count(P3, 0x38, ta, t), 1, "the egg-up chirp on the second press")
  step({}, 30)
  rf.assert(rec:count(P0, 0x2F, 0, t) >= 3, "cursor ticks while aiming: " .. rec:count(P0, 0x2F, 0, t))
  local slot = rf.read("eg_held") - 1
  local t0 = t
  step({ "a" }, 1)
  local n = 0
  while rf.read("spr_c2", slot) ~= yt.EGS.thrown do step({}, 1); n = n + 1; rf.assert(n < 10, "no launch") end
  step({}, 2)
  rf.assert_eq(rec:count(P0, 0x30, t0, t), 1, "the throw whoosh")
  local last, pings = 0, {}
  n = 0
  while yt.is_egg(slot) do
    step({}, 1); n = n + 1; rf.assert(n < 120, "the egg never broke")
    local r = yt.is_egg(slot) and rf.read("spr_1570", slot) or last
    if r ~= last then pings[r] = t; last = r end
  end
  step({}, 4)
  rec:stop()
  rf.assert(pings[1] and rec:count(P0, 0x31, pings[1] - 1, pings[1] + 2) == 1, "the first ricochet's ping")
  rf.assert(pings[2] and rec:count(P0, 0x32, pings[2] - 1, pings[2] + 2) == 1, "the second ricochet's higher ping")
  rf.assert(pings[3] and rec:count(P0, 0x33, pings[3] - 1, pings[3] + 2) == 1, "the third ricochet's highest ping")
  rf.assert_eq(rec:count(P3, 0x39, t - 8, t), 1, "the break")
  rf.pass()
end)
