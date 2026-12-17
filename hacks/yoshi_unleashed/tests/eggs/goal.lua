-- The goal (design/pillars.md pillar 10; design/eggs.md "Carried eggs"): the line walks through the goal tape with
-- Yoshi (TriggerGoalTape erases every sprite without $190F bit 1, SMWDisX bank_00.asm:14117-14168) and comes back in
-- order and colour when Mario next enters a level from the map on Yoshi.
-- @timeout 300
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local GOAL_TAPE = 0x7B

local function colours()
  local t = {}
  for _, e in ipairs(yt.eggs(yt.EGS.line)) do t[#t + 1] = e.colour end
  return table.concat(t, " ")
end

local function wait_mode(gm, limit, what)
  local n = 0
  while rf.read("game_mode") ~= gm do rf.wait(1); n = n + 1; rf.assert(n < limit, what) end
end

rf.test("eggs: the line walks through the goal and comes into the next level", function()
  yt.enter()
  for k = 1, 3 do rf.assert(yt.feed(), "swallow " .. k) end
  local line = yt.eggs(yt.EGS.line)
  rf.write("spr_1528", 1, line[2].slot)      -- yellow second, red third
  rf.write("spr_1528", 2, line[3].slot)
  rf.wait(2)
  -- a goal tape just ahead, its base below Mario's feet (GoalTape: Mario within 16 px past it and above its base,
  -- bank_01.asm:8816-8832)
  yt.spawn(GOAL_TAPE, rf.read("player_x") + 40, rf.read("player_y") + 40)
  local n = 0
  while rf.read("end_level_timer") == 0 do
    rf.hold({ "right" }, 1); n = n + 1
    rf.assert(n < 120, "the goal tape never triggered")
  end
  rf.wait(2)
  rf.assert_eq(rf.read("eg_count"), 3, "eggs in the line right after the goal tape")
  rf.wait(60)
  rf.assert_eq(#yt.eggs(yt.EGS.line), 3, "line eggs during the goal walk")
  rf.assert_eq(rf.read("eg_save_n"), 3, "eggs saved for the next level")

  wait_mode(rf.smw.GM_OVERWORLD, 1500, "no overworld after the goal")
  rf.assert_eq(rf.read("eg_save_n"), 3, "eggs saved on the map")
  -- enter a level from the map tile the real way (B): the level end saved the ridden Yoshi (bank_00.asm:4282-4285)
  -- and OWPU_EnterLevel brings him back in (bank_04.asm:1806-1809); no M0 switch needed (off for beta 1)
  n = 0
  while rf.read("game_mode") == rf.smw.GM_OVERWORLD do
    rf.press({ "b" }, 2, 8); n = n + 1
    rf.assert(n < 120, "the map never let Mario into a level")
  end
  wait_mode(rf.smw.GM_LEVEL, 900, "the level did not load")
  yt.settle()
  rf.assert(rf.read("riding_yoshi") ~= 0, "Mario is not on Yoshi in the next level")
  rf.wait(20)
  rf.assert_eq(rf.read("eg_count"), 3, "eggs in the line in the next level")
  rf.assert_eq(colours(), "0 1 2", "colours by line position in the next level")
  rf.pass()
end)
