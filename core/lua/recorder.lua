-- core/lua/recorder.lua : fun recorder for human play sessions (./rf play <hack>). Not a test.
-- Appends to <RF_OUT>/session.jsonl: a header line {"session":<unix time>,"rom":"<file>"} each time the script
-- starts (one per emulator window, or per power cycle: MesenCE restarts scripts then), then one line per 60 frames
-- with the watched RAM values and "input" = frames in which any pad 1 button was held. ./rf report <hack> splits
-- the log into sessions and reports the latest one with input (time per room/mode, restarts, idle stretches).
-- Watched names: the hack's telemetry/watch.txt, one line "<key> <ram name>" (keys `room`, `mode` and `restart`
-- are understood by the report; others are just logged). Values are logged in decimal.
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")
rf.load_ram_map()

local watch = {}
local wf = io.open(rf.HACK .. "/telemetry/watch.txt", "r")
if wf then
  for line in wf:lines() do
    local k, n = line:match("^%s*([%w_]+)%s+([%w_]+)")
    if k and rf.ram[n] then watch[#watch + 1] = { k, n } end
  end
  wf:close()
end

local out = assert(io.open(rf.OUT .. "/session.jsonl", "a"))
local rom = (emu.getRomInfo() or {}).name or "?"
out:write(string.format('{"session":%d,"rom":"%s"}\n', os.time(), (rom:gsub('[\\"]', ""))))
out:flush()
local BUTTONS = { "a", "b", "x", "y", "l", "r", "start", "select", "up", "down", "left", "right" }
local presses, frame = 0, 0

emu.addEventCallback(function()
  local i = emu.getInput(0)
  for _, b in ipairs(BUTTONS) do if i[b] then presses = presses + 1; break end end
end, emu.eventType.inputPolled)

emu.addEventCallback(function()
  frame = frame + 1
  if frame % 60 ~= 0 then return end
  local parts = { string.format('"f":%d,"t":%d,"input":%d', frame, os.time(), presses) }
  for _, w in ipairs(watch) do parts[#parts + 1] = string.format('"%s":%d', w[1], rf.read(w[2])) end
  out:write("{" .. table.concat(parts, ",") .. "}\n")
  out:flush()
  presses = 0
end, emu.eventType.endFrame)

print("recorder: logging to " .. rf.OUT .. "/session.jsonl")
