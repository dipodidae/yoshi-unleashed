-- Cold boot into Yoshi's Island 1 on a green Yoshi (rf.smw.enter_level opts.yoshi, design/flutter.md "Cold-boot tests
-- on Yoshi"): Mario rides, Yoshi is sprite $35 in his slot with the green palette, and he walks with Mario.
-- @timeout 90
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

rf.test("yoshi: cold boot into level 105 on a green Yoshi", function()
  yt.enter()
  local slot = rf.read("yoshi_slot") - 1
  rf.assert(slot >= 0, "no Yoshi slot (yoshi_slot = 0)")
  rf.assert_eq(rf.read("spr_num", slot), 0x35, "Yoshi's slot holds sprite $35")
  rf.assert_eq(rf.read("spr_status", slot), 0x08, "Yoshi is in the normal state")
  rf.assert_eq(rf.read("yoshi_color"), yt.GREEN, "Yoshi is green")
  local x = rf.read("player_x")
  rf.hold({ "right" }, 40)
  rf.assert(rf.read("player_x") > x, "Mario does not walk right (x stayed " .. x .. ")")
  rf.assert(rf.read("riding_yoshi") ~= 0, "Mario fell off Yoshi while walking")
  rf.screenshot("on_yoshi")
  rf.pass("riding a green Yoshi in slot " .. slot)
end)
