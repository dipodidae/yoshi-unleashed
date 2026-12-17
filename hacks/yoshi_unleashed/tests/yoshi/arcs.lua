-- Vanilla physics on Yoshi, the sim's ground truth (design/flutter_sim.py "vanilla on Yoshi, stand jump, B held"):
-- with the hooks' vanilla bytes written back (yt.vanilla_physics), a standing jump with B held takes off at $7D -77,
-- turns downward on frame 26, peaks 64.2 px up and lands on frame 53, for every power-up; a caped rider floats at
-- $7D $10 and lands on frame 93. Every pillar number comes from that sim, so this keeps it honest (±1 px, ±1 frame).
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local NAMES = { [0] = "small", "big", "cape", "fire" }

rf.test("yoshi: vanilla stand jump on Yoshi matches the sim for all 4 forms", function()
  yt.enter()
  yt.vanilla_physics()
  local got = {}
  for pw = 0, 3 do
    rf.write("powerup", pw)
    rf.wait(20)
    local tr = yt.jump(function() return true end)
    local name = NAMES[pw]
    local fall, apex = -128, nil
    for t = 0, #tr.v do
      if tr.v[t] > fall then fall = tr.v[t] end
      if not apex and tr.v[t] >= 0 then apex = t end
    end
    got[#got + 1] = string.format("%s: v0 %d apex %s peak %d land %s fall %d", name, tr.v[0], tostring(apex), tr.peak,
      tostring(tr.land), fall)
    rf.log(got[#got])
    rf.assert_eq(tr.v[0], -77, name .. ": takeoff $7D (DATA_00D2BD $B0 + gravity 3)")
    rf.assert_eq(apex, 26, name .. ": first frame with $7D >= 0 (gravity +3 a frame)")
    rf.assert(math.abs(tr.peak - 64.2) <= 1.0, name .. ": peak " .. tr.peak .. " px, sim 64.2")
    local land = pw == 2 and 93 or 53
    rf.assert(tr.land and math.abs(tr.land - land) <= 1, name .. ": landed on frame " .. tostring(tr.land) .. ", sim " .. land)
    rf.assert_eq(fall, pw == 2 and 16 or 67, name .. ": fastest fall $7D")
    rf.assert(rf.read("riding_yoshi") ~= 0, name .. ": fell off Yoshi")
    rf.wait(20)
  end
  rf.pass(table.concat(got, "; "))
end)
