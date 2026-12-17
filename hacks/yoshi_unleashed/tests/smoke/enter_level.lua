-- Smoke: rf.smw.enter_level (packs/smw/lua/smw.lua) takes a cold boot straight into level 105 with Mario in
-- control and the header's timer, the facility every level test builds on. Change LEVEL to your first level.
-- @timeout 60
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local LEVEL = 0x105

rf.test("enter_level: cold boot into level " .. string.format("%03X", LEVEL), function()
  local frames = rf.smw.enter_level(LEVEL)
  rf.assert_eq(rf.read("game_mode"), rf.smw.GM_LEVEL, "game mode")
  rf.assert_eq(rf.read("uber_level"), LEVEL, "level number (LM/UberASM)")
  rf.assert_eq(rf.read("timer_hundreds"), rf.smw.header_timer(LEVEL), "timer from the level header")
  local x = rf.read("player_x")
  rf.hold({ "right" }, 40)
  rf.assert(rf.read("player_x") > x, "Mario does not walk right (x stayed " .. x .. ")")
  rf.screenshot("level")
  rf.pass("in level " .. string.format("%03X", LEVEL) .. " after " .. frames .. " frames")
end)
