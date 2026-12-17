-- The map's saved slots reach the level (the path the M0 switch used, design/flutter.md "M0 switch"; the switch is
-- off for beta 1, so the test writes the slots itself, rule 8): on a cold-boot map the current player's saved Yoshi
-- (saved_player_yoshi = green $0A) and saved powerup (saved_player_powerup = 2, cape), then entering a level from the
-- map tile (B) copies them in (OWPU_EnterLevel, SMWDisX bank_04.asm:1804-1809), so Mario starts the level caped on a
-- green Yoshi. The cold-boot map stands on level 0's tile; which level it is does not matter here.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local GREEN = 0x0A      -- yoshi_color (packs/smw/RAM.md)

local function wait_mode(gm, limit, what)
  local n = 0
  while rf.read("game_mode") ~= gm do
    rf.wait(1); n = n + 1
    rf.assert(n <= limit, what .. " not reached (game_mode " .. rf.read("game_mode") .. ")")
  end
end

rf.test("yoshi: a caped Mario on Yoshi saved on the map starts the level that way", function()
  wait_mode(rf.smw.GM_TITLE, 1200, "title screen")
  rf.write("overworld_override", 0)
  rf.write("game_mode", rf.smw.GM_FADE_TO_OVERWORLD)
  wait_mode(rf.smw.GM_OVERWORLD, 600, "overworld")
  rf.wait(10)
  rf.write("saved_player_yoshi", GREEN)      -- player 1's slots (PlayerTurnLvl is 0 on a cold boot)
  rf.write("saved_player_powerup", 2)
  rf.wait(2)
  rf.press({ "b" }, 4, 4)
  wait_mode(rf.smw.GM_LEVEL, 900, "a level from the map tile")
  rf.wait(60)
  rf.assert_eq(rf.read("powerup"), 2, "Mario starts the level caped")
  rf.assert(rf.read("riding_yoshi") ~= 0, "Mario entered the level without Yoshi")
  rf.assert_eq(rf.read("yoshi_color"), GREEN, "the Yoshi in the level is green")
  rf.screenshot("level_caped_on_yoshi")
  rf.pass("caped on Yoshi in level " .. string.format("%03X", rf.read("uber_level")))
end)
