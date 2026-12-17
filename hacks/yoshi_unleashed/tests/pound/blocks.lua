-- Blocks give way (design/pillars.md pillar 16, rule "Blocks"; design/pound.md "Landing"): a column of 3 turn blocks
-- under the drop shatters block by block (pd_breaks counts each) and Yoshi lands on the ground below it, the tiles turned
-- to air; a coin ? block under him is hit as a head-bump hits it: it bumps, pays its coin, turns used and he stands on
-- top of it (not launched as a block bounced from above launches him), and its coin sound plays with the kapow beside it
-- on the other port ($1DF9 $38: a block's sound keeps $1DFC). The
-- blocks are written into the level's tile buffer (yt.block) under both of Yoshi's feet while he hangs in the flip.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local TURN, COIN_Q, USED, AIR = 0x11E, 0x124, 0x132, 0x025   -- as tests/eggs/blocks.lua

-- the tile columns under Yoshi's feet (Mario + 5 and + 11: design/pound.md)
local function feet_cols()
  local x, c = rf.read("player_x"), {}
  c[(x + 5) // 16] = true
  c[(x + 11) // 16] = true
  local list = {}
  for k in pairs(c) do list[#list + 1] = k end
  return list
end

-- a pound from a stand jump; once it hangs, Mario is put `feet` px above the ground (his feet), returns the frames to land
local function pound_from(ground, feet, place)
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  rf.hold({}, 2)
  rf.write("player_y", ground - feet - 48)
  place()
  local n = 0
  repeat
    rf.hold({}, 1); n = n + 1; rf.assert(n < 150, "the drop never landed")
  until rf.read("pd_state") == yt.PDS.impact
  return n
end

rf.test("pound: drills a turn-block column, hits a ? block from above", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.still()
  local y0 = rf.read("player_y")
  local ground = y0 + 48                           -- the ground's top: Yoshi's feet standing
  local cols

  local breaks0 = rf.read("pd_breaks")
  pound_from(ground, 72, function()
    cols = feet_cols()                             -- frozen in the pound: his X stays
    for _, c in ipairs(cols) do
      for r = 1, 3 do yt.block(c * 16, ground - 16 * r, TURN) end
    end
  end)
  rf.assert_eq((rf.read("pd_breaks") - breaks0) & 0xFF, 3 * #cols, "turn blocks shattered")
  rf.assert_eq(rf.read("player_y"), y0, "the drill did not land on the ground under the column")
  for _, c in ipairs(cols) do
    for r = 1, 3 do rf.assert_eq(yt.tile(c * 16, ground - 16 * r), AIR, "a turn block is still there") end
  end
  yt.pound_over()
  yt.still()

  local coins, hits0 = rf.read("coins"), rf.read("pd_hits")
  local snd = yt.listen_sfx()
  pound_from(ground, 56, function()
    cols = feet_cols()
    for _, c in ipairs(cols) do yt.block(c * 16, ground - 16, COIN_Q) end
  end)
  rf.wait(4)
  snd:stop()
  rf.assert(snd:count(3, 0x01, -1, 0) >= 1, "no coin sound ($1DFC $01) from the ? block hit from above")
  rf.assert_eq(snd:count(0, 0x38, -1, 0), 1, "the kapow on $1DF9 beside the coin (Pound thud $38)")
  rf.assert_eq(snd:count(3, 0x09, -1, 0), 0, "the kapow took $1DFC from the coin")
  rf.assert_eq(rf.read("player_y"), y0 - 16, "the drop did not land on the ? block")
  rf.assert_eq((rf.read("pd_hits") - hits0) & 0xFF, #cols, "blocks hit from above")
  rf.wait(30)
  rf.assert_eq(rf.read("coins") - coins, #cols, "coins paid by the ? blocks")
  for _, c in ipairs(cols) do
    rf.assert_eq(yt.tile(c * 16, ground - 16), USED, "the ? block did not turn used")
  end
  rf.assert_eq(rf.read("player_y"), y0 - 16, "Yoshi did not stay on the used block")
  rf.pass(string.format("%d turn blocks drilled; %d ? blocks hit from above, coins paid", 3 * #cols, #cols))
end)
