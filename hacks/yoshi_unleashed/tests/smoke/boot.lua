-- Smoke: the SA-1 build boots cold to the title screen, keeps running, and the title is captured.
-- RAM is read at its SA-1 address (packs/smw/RAM.md): game_mode $006100, frame_counter $003013.
-- @timeout 60
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local TITLE = 7          -- GameMode_TitleScreen, SMWDisX rammap.asm:989

rf.test("boot: cold start reaches the title screen", function()
  local f = 0
  while rf.read("game_mode") ~= TITLE do
    rf.wait(1)
    f = f + 1
    rf.assert(f <= 900, "no title screen within 900 frames (game_mode=" .. rf.read("game_mode") .. ")")
  end
  rf.wait(120)                                   -- let the title fade in fully
  rf.assert_eq(rf.read("game_mode"), TITLE, "left the title screen on its own")
  local fc = rf.read("frame_counter")
  rf.wait(60)
  rf.assert(rf.read("frame_counter") ~= fc, "frame counter stopped: the game hung on the title screen")
  rf.screenshot("title")
  rf.pass("title screen after " .. f .. " frames")
end)
