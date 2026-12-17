-- The M0 switch is off for beta 1 (design/pitch.md "Yoshi in M0", design/flutter.md "M0 switch"; human 2026-12-17;
-- uberasm/gamemode/map_yoshi.asm !m0_map_yoshi = !m0_map_cape = 0): from a cold boot the map leaves the current
-- player's saved Yoshi (saved_player_yoshi) at 0 and gives no cape (saved_player_powerup stays below 2), as vanilla
-- does on a new game, and entering a level from the map tile (B) brings no Yoshi in (OWPU_EnterLevel copies the
-- saved slots, SMWDisX bank_04.asm:1804-1809). Without a save file the cold-boot map stands on level 0's tile; which
-- level it is does not matter here.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local function wait_mode(gm, limit, what)
  local n = 0
  while rf.read("game_mode") ~= gm do
    rf.wait(1); n = n + 1
    rf.assert(n <= limit, what .. " not reached (game_mode " .. rf.read("game_mode") .. ")")
  end
end

rf.test("yoshi: the map gives no free Yoshi or cape (M0 switch off)", function()
  wait_mode(rf.smw.GM_TITLE, 1200, "title screen")
  rf.write("overworld_override", 0)
  rf.write("game_mode", rf.smw.GM_FADE_TO_OVERWORLD)
  wait_mode(rf.smw.GM_OVERWORLD, 600, "overworld")
  rf.wait(10)
  rf.assert_eq(rf.read("saved_player_yoshi"), 0, "saved Yoshi on a new game's map")
  rf.assert(rf.read("saved_player_powerup") ~= 2, "the map gave Mario a cape")
  rf.press({ "b" }, 4, 4)
  wait_mode(rf.smw.GM_LEVEL, 900, "a level from the map tile")
  rf.wait(60)
  rf.assert_eq(rf.read("riding_yoshi"), 0, "Mario entered the level on Yoshi")
  rf.assert_eq(rf.read("carry_yoshi"), 0, "Mario brought a Yoshi into the level")
  rf.assert(rf.read("powerup") ~= 2, "Mario starts the level caped")
  rf.pass("no Yoshi, powerup " .. rf.read("powerup") .. " in level " .. string.format("%03X", rf.read("uber_level")))
end)
