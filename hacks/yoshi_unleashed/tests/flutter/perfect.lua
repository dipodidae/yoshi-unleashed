-- Perfect Flutter (design/pillars.md pillar 2, rule "Start (Perfect Flutter)"): a standing jump, B released for one
-- frame and pressed again on frame p. Inside the window (sim: p = 22..29) the flutter starts at once with the speed
-- zeroed and peaks at least 15 px over the held flutter (sim: 86.4-87.9 vs 68.3) with its own sound ($1DFC $3C,
-- the ding, once) and a puff at Yoshi's feet (smoke sprite 1, once: pillar 5); just outside it (p = 21, 30) it is a
-- plain flutter, at most 2 px over the held one, without that sound or puff.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local HELD = 68.3                                       -- flutter_sim.py: stand jump, B held
local CASES = { { p = 22, perfect = true }, { p = 25, perfect = true }, { p = 29, perfect = true },
  { p = 21, perfect = false }, { p = 30, perfect = false } }

rf.test("flutter: Perfect Flutter window at the peak", function()
  yt.enter()
  local got = {}
  for _, c in ipairs(CASES) do
    local seen = false
    local snd, puffs = yt.listen_sfx(), yt.listen_puffs()
    local tr = yt.jump(function(t) return t ~= c.p - 1 end, {
      each = function(t) snd.t = t or -1; if t and rf.read("fl_perfect") ~= 0 then seen = true end end })
    snd:stop()
    puffs:stop()
    rf.assert_eq(#puffs.list, c.perfect and 1 or 0, "re-press on frame " .. c.p .. ": puffs at Yoshi's feet")
    local cue = snd:count(3, 0x3C, -1, 9999)
    got[#got + 1] = string.format("p%d: peak %d%s", c.p, tr.peak, seen and " perfect" or "")
    rf.log(got[#got])
    rf.assert(seen == c.perfect, "re-press on frame " .. c.p .. ": Perfect Flutter " .. tostring(seen))
    rf.assert_eq(cue, c.perfect and 1 or 0, "re-press on frame " .. c.p .. ": Perfect Flutter sounds ($1DFC $3C)")
    if c.perfect then
      rf.assert(tr.peak >= HELD + 15, "re-press on frame " .. c.p .. ": peak " .. tr.peak .. " < held + 15")
    else
      rf.assert(tr.peak <= HELD + 2, "re-press on frame " .. c.p .. ": peak " .. tr.peak .. " > held + 2")
    end
    rf.wait(20)
  end
  rf.pass(table.concat(got, "; "))
end)
