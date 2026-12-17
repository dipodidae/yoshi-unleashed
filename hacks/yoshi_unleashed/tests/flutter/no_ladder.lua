-- Never a ladder (design/pillars.md pillar 3): the worst-case B sequences from design/flutter_sim.py (worst_inputs:
-- the sequence that ends highest after 8 s of chained flutters, plain and caped rider) replayed on Yoshi. The game
-- follows the sim within 2 px on every frame, and the best height in every later 2-second window stays below the
-- first window's: chaining flutters keeps Yoshi up but always sinks.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")
local worst = require("flutter_worst")      -- generated: flutter_sim.py --export

local function replay(seq)
  local tr = yt.jump(function(t) return seq.bits:sub(t + 1, t + 1) == "1" end, { max = #seq.bits })
  local n, off = #seq.bits - 1, 0
  for t = 0, n do
    if tr.h[t] == nil then rf.fail("landed on frame " .. t .. " (the sim never lands)") end
    local d = tr.h[t] - seq.h[t + 1]
    if math.abs(d) > math.abs(off) then off = d end
    rf.assert(math.abs(d) <= 2, string.format("frame %d: %d px, sim %.1f", t, tr.h[t], seq.h[t + 1]))
  end
  local wins = {}
  for w = 0, n // 120 - 1 do
    local m = -1e9
    for t = w * 120, w * 120 + 119 do if tr.h[t] > m then m = tr.h[t] end end
    wins[#wins + 1] = m
    if w > 0 then rf.assert(m < wins[1], "window " .. w + 1 .. " reached " .. m .. " px, the first " .. wins[1]) end
  end
  return table.concat(wins, " "), off
end

rf.test("flutter: the worst-case chains sink, plain and caped", function()
  yt.enter()
  local plain, po = replay(worst.plain)
  rf.log("plain window maxima: " .. plain .. " (largest gap to the sim " .. po .. " px)")
  rf.wait(60)
  yt.settle()
  rf.write("powerup", 2)
  rf.wait(20)
  local cape, co = replay(worst.cape)
  rf.log("caped window maxima: " .. cape .. " (largest gap to the sim " .. co .. " px)")
  rf.pass("plain " .. plain .. "; caped " .. cape)
end)
