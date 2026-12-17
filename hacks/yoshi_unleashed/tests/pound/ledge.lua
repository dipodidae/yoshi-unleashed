-- The drop lands on every floor (design/pound.md "Speeds"): at $7F a frame moves 7 or 8 px, and a ledge (a top-solid
-- tile, $100) catches feet that end 0-7 px into it, so a drop from any height lands on it: 8 drops from 40-47 px above a
-- ledge one tile over the ground all stop on the ledge, none falls through to the ground.
-- @timeout 180
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local LEDGE = 0x100

rf.test("pound: the drop lands on a ledge from any height", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.still()
  local y0 = rf.read("player_y")
  local ground = y0 + 48
  local x = rf.read("player_x")
  for _, c in ipairs({ (x + 5) // 16, (x + 11) // 16 }) do yt.block(c * 16, ground - 16, LEDGE) end
  local top = ground - 16
  local got = {}
  for k = 0, 7 do
    yt.hop(12, 4)
    rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
    rf.hold({}, 2)
    rf.assert_eq(rf.read("player_x"), x, "drop " .. k .. ": Mario drifted off the ledge's column before the pound")
    rf.write("player_y", top - 40 - k - 48)
    local n = 0
    repeat
      rf.hold({}, 1); n = n + 1; rf.assert(n < 120, "drop " .. k .. ": never landed")
    until rf.read("pd_state") == yt.PDS.impact
    rf.assert_eq(rf.read("player_y"), top - 48, "drop " .. k .. " (from " .. (40 + k) .. " px) did not stop on the ledge")
    got[#got + 1] = n
    yt.pound_over()
    yt.still()
    rf.assert_eq(rf.read("player_y"), top - 48, "after drop " .. k .. " Yoshi is no longer on the ledge")
  end
  rf.pass("8 drops from 40-47 px stopped on the ledge (frames to land: " .. table.concat(got, " ") .. ")")
end)
