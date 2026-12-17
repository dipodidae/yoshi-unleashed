-- Wings stay vanilla (design/pillars.md rule "Who"): while Yoshi has wings (`yoshi_wings` = 2, forced every frame
-- here as a wing shell would set it) a held jump never starts a flutter, and the whole arc is the same as with the
-- hooks' vanilla bytes written back (yt.vanilla_physics), frame by frame: $7D exact, height within 1 px.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function wings() rf.write("yoshi_wings", 2) end   -- Yoshi clears it each frame; the player code reads last frame's

rf.test("flutter: a winged Yoshi uses the vanilla wing physics", function()
  yt.enter()
  local count = rf.read("fl_count")
  local ours = yt.jump(function() return true end, { max = 400, each = wings })
  rf.assert_eq(rf.read("fl_count"), count, "a flutter started on a winged Yoshi")
  rf.wait(30)
  yt.vanilla_physics()
  local van = yt.jump(function() return true end, { max = 400, each = wings })
  rf.assert_eq(ours.land, van.land, "landing frame")
  for t = 0, #van.v do                                  -- $7D exact; height within 1 px (each run starts at its own
    rf.assert(ours.v[t] == van.v[t] and math.abs(ours.h[t] - van.h[t]) <= 1,   -- sub-pixel position)
      string.format("frame %d: ours $7D %s h %s, vanilla $7D %s h %s", t, tostring(ours.v[t]), tostring(ours.h[t]),
        tostring(van.v[t]), tostring(van.h[t])))
  end
  rf.pass("winged arc = vanilla for " .. #van.v .. " frames, landing on frame " .. tostring(van.land))
end)
