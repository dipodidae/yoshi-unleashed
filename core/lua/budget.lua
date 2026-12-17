-- core/lua/budget.lua : CPU budget probe for spikes (./rf spike). Game-agnostic.
--
--   local budget = require("budget")
--   local r = budget.measure(600)      -- inside rf.test: runs 600 frames, returns stats and prints RF_BUDGET
--   budget.start(); <drive the game frame by frame>; local r = budget.stop()   -- same stats, your own inputs
--
-- The pack names two exec addresses (pack.toml [budget]): frame_start = where one pass of the game's logic
-- begins, frame_end = where it ends (before waiting for NMI). Per pass we record master clocks between them.
-- NTSC frame = 1364 master clocks per scanline x 262 scanlines = 357368 (non-interlaced).
-- A lag frame = an emulated frame in which frame_end never ran (the logic did not finish in time).
local rf = require("rf")
local budget = {}
local FRAME_CLOCKS = 1364 * 262
local run = nil

function budget.start()
  local s = tonumber(os.getenv("RF_BUDGET_START") or "")
  local e = tonumber(os.getenv("RF_BUDGET_END") or "")
  if not s or not e then error("pack.toml has no [budget] frame_start / frame_end") end
  local clock = function() return emu.getState()["masterClock"] end
  local r = { s = s, e = e, frames = 0, passes = 0, sum = 0, worst = 0, ended = false, lag = 0 }
  r.r1 = emu.addMemoryCallback(function() r.t0 = clock() end, emu.callbackType.exec, s, s)
  r.r2 = emu.addMemoryCallback(function()
    if r.t0 then
      local d = clock() - r.t0
      r.passes = r.passes + 1; r.sum = r.sum + d; if d > r.worst then r.worst = d end
      r.t0 = nil
    end
    r.ended = true
  end, emu.callbackType.exec, e, e)
  r.r3 = emu.addEventCallback(function()
    r.frames = r.frames + 1
    if not r.ended then r.lag = r.lag + 1 end
    r.ended = false
  end, emu.eventType.endFrame)
  run = r
end

function budget.stop()
  local r = run
  if not r then error("budget.stop() without budget.start()") end
  run = nil
  emu.removeMemoryCallback(r.r1, emu.callbackType.exec, r.s, r.s)
  emu.removeMemoryCallback(r.r2, emu.callbackType.exec, r.e, r.e)
  emu.removeEventCallback(r.r3, emu.eventType.endFrame)
  local out = {
    frames = r.frames, passes = r.passes, lag = r.lag,
    avg_pct = r.passes > 0 and (100 * r.sum / r.passes / FRAME_CLOCKS) or 0,
    max_pct = 100 * r.worst / FRAME_CLOCKS,
  }
  print(string.format("RF_BUDGET: frames=%d passes=%d lag=%d avg=%.1f%% max=%.1f%%", out.frames, out.passes, out.lag,
    out.avg_pct, out.max_pct))
  return out
end

function budget.measure(frames)
  budget.start()
  rf.wait(frames)
  local r = budget.stop()
  r.frames = frames
  return r
end

return budget
