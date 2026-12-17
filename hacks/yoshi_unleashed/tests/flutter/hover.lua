-- Hover jump (design/pillars.md pillar 1, rules "Start (hover)", "Acceleration", "End"): on Yoshi a standing jump with
-- B held starts kicking once $7D > 22 and flutters as design/flutter_sim.py says: kicks from frame 35 for 47 frames,
-- peak 68.3 px (vanilla 64.2), lands on frame 118 (vanilla 53, so the hover more than doubles the airtime). Every form
-- but the cape (cape.lua) has the same physics: small and fire are checked.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

rf.test("flutter: hover jump on Yoshi matches the sim", function()
  yt.enter()
  local got = {}
  for _, pw in ipairs({ 0, 3 }) do
    rf.write("powerup", pw)
    rf.wait(20)
    local count = rf.read("fl_count")
    local tr = yt.jump(function() return true end)
    local n, first = yt.frames_in(tr, 2)
    local name = pw == 0 and "small" or "fire"
    got[#got + 1] = string.format("%s: kicks %d from %s, peak %d, land %s", name, n, tostring(first), tr.peak,
      tostring(tr.land))
    rf.log(got[#got])
    rf.assert_eq((rf.read("fl_count") - count) & 0xFF, 1, name .. ": one flutter started")
    rf.assert(first and math.abs(first - 35) <= 1, name .. ": kicks from frame " .. tostring(first) .. ", sim 35")
    rf.assert(math.abs(n - 47) <= 1, name .. ": kicked " .. n .. " frames, sim 47")
    rf.assert(math.abs(tr.peak - 68.3) <= 2, name .. ": peak " .. tr.peak .. " px, sim 68.3")
    rf.assert(tr.land and math.abs(tr.land - 118) <= 2, name .. ": landed on frame " .. tostring(tr.land) .. ", sim 118")
    rf.assert(tr.land >= 2 * 53, name .. ": the hover at least doubles the vanilla airtime (53 frames)")
    rf.assert(rf.read("riding_yoshi") ~= 0, name .. ": fell off Yoshi")
    rf.wait(20)
  end
  rf.pass(table.concat(got, "; "))
end)
