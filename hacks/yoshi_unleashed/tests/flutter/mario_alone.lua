-- Mario alone never flutters (design/pillars.md pillar 1): without Yoshi, with the flutter hooks live, a standing
-- jump with B held is the vanilla jump for every form (the same numbers tests/yoshi/arcs.lua measures with the hooks'
-- vanilla bytes written back: takeoff $7D -77, $7D >= 0 from frame 26, peak 64 px, landing on frame 53; a caped
-- Mario floats at $10 and lands on frame 93), and no flutter starts.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local NAMES = { [0] = "small", "big", "cape", "fire" }

rf.test("flutter: Mario alone jumps as vanilla, all 4 forms", function()
  yt.enter({ yoshi = false })
  rf.assert_eq(rf.read("riding_yoshi"), 0, "no Yoshi")
  local count = rf.read("fl_count")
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
    rf.assert_eq(tr.v[0], -77, name .. ": takeoff $7D")
    rf.assert_eq(apex, 26, name .. ": first frame with $7D >= 0")
    rf.assert(math.abs(tr.peak - 64.2) <= 1.0, name .. ": peak " .. tr.peak .. " px, vanilla 64.2")
    local land = pw == 2 and 93 or 53
    rf.assert(tr.land and math.abs(tr.land - land) <= 1, name .. ": landed on frame " .. tostring(tr.land) .. ", vanilla " .. land)
    rf.assert_eq(fall, pw == 2 and 16 or 67, name .. ": fastest fall $7D")
    rf.wait(20)
  end
  rf.assert_eq(rf.read("fl_count"), count, "a flutter started without Yoshi")
  rf.pass(table.concat(got, "; "))
end)
