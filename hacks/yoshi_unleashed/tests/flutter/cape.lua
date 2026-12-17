-- The cape catches (design/pillars.md pillar 4, rules "Cape rider", "Cooldown"): with a caped rider and B held the
-- vanilla float waits, so Yoshi kicks as a plain rider does (sim: from frame 35, 47 frames, peak 68.3); when the kicks
-- end with B held the cape float opens: the fall is held at $10 (vanilla lets one gravity step pass it: sim max 17)
-- all the way down, and Yoshi lands on frame 161 (sim), 43 frames after a plain rider.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

rf.test("flutter: caped rider kicks first, then the cape floats", function()
  yt.enter({ powerup = 2 })
  rf.wait(10)
  local tr = yt.jump(function() return true end)
  local n, first, last = yt.frames_in(tr, 2)
  rf.assert(n > 0, "a caped rider never kicked: the float did not wait")
  local fall = -128
  for t = last + 1, tr.land or #tr.v do if tr.v[t] > fall then fall = tr.v[t] end end
  local msg = string.format("kicks %d from %d, peak %d, fall after the kicks <= %d, land %s", n, first, tr.peak, fall,
    tostring(tr.land))
  rf.log(msg)
  rf.assert(math.abs(first - 35) <= 1, "kicks from frame " .. first .. ", sim 35")
  rf.assert(math.abs(n - 47) <= 1, "kicked " .. n .. " frames, sim 47")
  rf.assert(math.abs(tr.peak - 68.3) <= 2, "peak " .. tr.peak .. " px, sim 68.3")
  rf.assert(fall >= 16 and fall <= 18, "fall after the kicks reached $7D " .. fall .. ": the cape float is $10")
  rf.assert(tr.land and math.abs(tr.land - 161) <= 2, "landed on frame " .. tostring(tr.land) .. ", sim 161")
  rf.pass(msg)
end)
