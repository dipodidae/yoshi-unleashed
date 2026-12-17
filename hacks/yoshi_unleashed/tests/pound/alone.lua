-- Mario alone never pounds (design/pillars.md pillar 12, rule "Who"): without Yoshi, Down held in the air for 30
-- frames starts nothing, and his jump falls as vanilla's (the same landing frame with and without Down held).
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function jump(hold)
  rf.hold({ "b" }, 12)
  local n = 0
  repeat rf.hold(hold, 1); n = n + 1; rf.assert(n < 200, "no landing") until rf.read("player_in_air") == 0
  return n
end

rf.test("pound: Mario alone never pounds", function()
  yt.enter({ yoshi = false })
  rf.assert_eq(rf.read("riding_yoshi"), 0, "no Yoshi")
  local started = rf.read("pd_started")
  local plain = jump({})
  yt.settle()
  local down = jump({ "down" })
  rf.assert_eq((rf.read("pd_started") - started) & 0xFF, 0, "Mario alone started a pound")
  rf.assert_eq(down, plain, "Down held changed Mario's jump")
  rf.pass(string.format("landed %d frames after B both ways", plain))
end)
