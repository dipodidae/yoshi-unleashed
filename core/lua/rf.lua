-- core/lua/rf.lua : test library for headless MesenCE tests (ported from HUSH tests/lib/hush.lua).
--
--   package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
--   local rf = require("rf")
--   rf.test("boots", function()
--     rf.wait(60); rf.hold({"right"}, 30)
--     rf.assert(rf.read("frame_counter") >= 0, "reads work")
--     rf.pass()
--   end)
--
-- The body runs as a coroutine advanced once per emulated frame (endFrame). rf.wait/hold/press/play yield.
-- RAM names come from the pack's RAM.md and the hack's RAM.md (rows: | `name` | `$7Exxxx` | bytes | ...).
-- Addresses are S-CPU addresses: WRAM $7E0000-$7FFFFF, or on SA-1 ROMs I-RAM $003000-$0037FF, BW-RAM
-- $006000-$007FFF and $400000-$41FFFF (SA-1 Pack docs/memory-map-summary.html "RAM banks"), read via the bus.
-- MesenCE 2.2.1 Lua API (UI/Debugger/Documentation/LuaDocumentation.json): emu.read/write, setInput,
-- addEventCallback, addMemoryCallback, loadSavestate/createSavestate (exec callbacks only), takeScreenshot, stop.

local rf = {}

rf.ROOT = os.getenv("RF_ROOT") or "."
rf.OUT = os.getenv("RF_OUT") or "."
rf.HACK = os.getenv("RF_HACK_DIR") or "."
rf.PACK = os.getenv("RF_PACK_DIR") or "."

-- Pack helpers: <pack>/lua/<name>.lua is reachable as require("<name>"), and the module named after the pack
-- as rf.<pack> (rf.smw.enter_level, packs/smw/lua/smw.lua), loaded on first use.
package.path = rf.PACK .. "/lua/?.lua;" .. package.path
local PACK_NAME = rf.PACK:match("([^/]+)/*$")
setmetatable(rf, { __index = function(t, k)
  if k == PACK_NAME then local m = require(k); rawset(t, k, m); return m end
end })

local BUTTONS = { "a", "b", "x", "y", "l", "r", "start", "select", "up", "down", "left", "right" }
local WRAM = emu.memType.snesWorkRam
local BUS = emu.memType.snesMemory
rf.WRAM = WRAM

-- memory type + offset for an S-CPU address (nil if it is not RAM we know how to read)
local function locate(a)
  if a >= 0x7E0000 and a <= 0x7FFFFF then return WRAM, a - 0x7E0000 end
  local bank, lo = a >> 16, a & 0xFFFF
  if bank <= 0x3F and ((lo >= 0x3000 and lo <= 0x37FF) or (lo >= 0x6000 and lo <= 0x7FFF)) then return BUS, a end
  if bank == 0x40 or bank == 0x41 then return BUS, a end
  return nil
end

-- ---------------------------------------------------------------------------
-- RAM map
-- ---------------------------------------------------------------------------
rf.ram = {}

local function load_ram_file(path, required)
  local f = io.open(path, "r")
  if not f then
    if required then error("cannot open " .. path) end
    return 0
  end
  local n = 0
  for line in f:lines() do
    local name, addr, bytes = line:match("^|%s*`([%w_]+)`%s*|%s*`%$(%x+)`%s*|%s*(%d+)%s*|")
    if name then
      local a = tonumber(addr, 16)
      local mem, off = locate(a)
      if not mem then error(path .. ": " .. name .. " is not WRAM ($7E0000-$7FFFFF) or SA-1 I-RAM/BW-RAM") end
      rf.ram[name] = { addr = off, bytes = tonumber(bytes), cpu = a, mem = mem }
      n = n + 1
    end
  end
  f:close()
  return n
end

function rf.load_ram_map()
  local n = load_ram_file(rf.PACK .. "/RAM.md", true) + load_ram_file(rf.HACK .. "/RAM.md", false)
  if n == 0 then error("no RAM rows parsed from the pack/hack RAM.md") end
end

local function entry(name, lvl)
  local e = rf.ram[name]
  if not e then error("unknown RAM name '" .. tostring(name) .. "' (add it to RAM.md with a citation)", lvl + 1) end
  return e
end

-- rf.read("x") -> 1/2-byte value; rf.read("arr", i) -> byte i of an array row (bytes > 2)
function rf.read(name, index)
  local e = entry(name, 2)
  if e.bytes > 2 then
    if index == nil or index < 0 or index >= e.bytes then error("'" .. name .. "' needs an index 0.." .. e.bytes - 1, 2) end
    return emu.read(e.addr + index, e.mem, false)
  end
  if e.bytes == 2 then return emu.read(e.addr, e.mem, false) + 256 * emu.read(e.addr + 1, e.mem, false) end
  return emu.read(e.addr, e.mem, false)
end

function rf.write(name, v, index)
  local e = entry(name, 2)
  local a = e.addr + (index or 0)
  emu.write(a, v & 0xFF, e.mem)
  if e.bytes == 2 then emu.write(a + 1, (v >> 8) & 0xFF, e.mem) end
end

function rf.peek_addr(a) return emu.read(a - 0x7E0000, WRAM, false) end
function rf.poke_addr(a, v) emu.write(a - 0x7E0000, v & 0xFF, WRAM) end

-- ---------------------------------------------------------------------------
-- Results
-- ---------------------------------------------------------------------------
local finished = false

function rf.pass(msg)
  if finished then return end
  finished = true
  print("RF_RESULT: PASS" .. (msg and (" - " .. msg) or ""))
  emu.stop(0)
end

function rf.fail(msg)
  if finished then return end
  finished = true
  print("RF_RESULT: FAIL - " .. tostring(msg))
  emu.stop(1)
end

function rf.assert(cond, msg) if not cond then error({ rf_fail = msg or "assertion failed" }, 2) end end

function rf.assert_eq(actual, expected, msg)
  if actual ~= expected then
    error({ rf_fail = string.format("%s (expected %s, got %s)", msg or "assert_eq", tostring(expected), tostring(actual)) }, 2)
  end
end

function rf.log(...) print("[rf] " .. table.concat({ ... }, " ")) end

function rf.screenshot(name)
  local path = string.format("%s/%s.png", rf.OUT, name or "screenshot")
  local f = io.open(path, "wb")
  if not f then rf.log("screenshot failed: " .. path); return nil end
  f:write(emu.takeScreenshot())
  f:close()
  return path
end

-- ---------------------------------------------------------------------------
-- Frame scheduler
-- ---------------------------------------------------------------------------
local co, held, wait_left, state_pending, frame = nil, {}, 0, false, 0

function rf.frame() return frame end

local function resume()
  if finished or not co or state_pending then return end
  if wait_left > 0 then wait_left = wait_left - 1; if wait_left > 0 then return end end
  local ok, err = coroutine.resume(co)
  if not ok then
    if type(err) == "table" and err.rf_fail then rf.fail(err.rf_fail)
    else rf.fail("script error: " .. tostring(err) .. "\n" .. debug.traceback(co)) end
  elseif coroutine.status(co) == "dead" and not finished then
    rf.fail("test body ended without rf.pass() or rf.fail()")
  end
end

function rf.wait(n)
  n = n or 1
  if n <= 0 then return end
  wait_left = n
  coroutine.yield()
end

local function held_table(buttons)
  local t = {}
  for _, b in ipairs(BUTTONS) do t[b] = false end
  for _, b in ipairs(buttons or {}) do
    local k = b:lower()
    if t[k] == nil then error("unknown button '" .. b .. "' (valid: " .. table.concat(BUTTONS, ",") .. ")", 3) end
    t[k] = true
  end
  return t
end

function rf.hold(buttons, n) held = held_table(buttons); rf.wait(n); held = held_table({}) end
function rf.press(buttons, frames, gap) rf.hold(buttons, frames or 2); rf.wait(gap or 2) end

-- Input script: one step per line, '#' comments: "<frames> <button>[+<button>...]" or "<frames> -"
function rf.play(path)
  if path:sub(1, 1) ~= "/" then path = rf.HACK .. "/" .. path end
  local f = assert(io.open(path, "r"), "cannot open input script " .. path)
  for line in f:lines() do
    line = line:gsub("#.*$", ""):match("^%s*(.-)%s*$")
    if line ~= "" then
      local n, btns = line:match("^(%d+)%s+(%S+)$")
      if not n then error("bad input script line: '" .. line .. "'") end
      local list = {}
      if btns ~= "-" then for b in btns:gmatch("[^+]+") do list[#list + 1] = b end end
      rf.hold(list, tonumber(n))
    end
  end
  f:close()
end

-- Installed by rf.test only: setInput with explicit false forces a button off (MesenCE Core/Debugger/LuaApi.cpp
-- SetInput), so outside a test (the play recorder requires this file) it would swallow the human's controller.
local function drive_input() emu.addEventCallback(function() emu.setInput(held, 0) end, emu.eventType.inputPolled) end

-- ---------------------------------------------------------------------------
-- Savestates made by agents (never by hand): emu.loadSavestate/createSavestate only work in an exec callback.
-- ---------------------------------------------------------------------------
local function in_exec(fn)
  state_pending = true
  local ref
  ref = emu.addMemoryCallback(function()
    emu.removeMemoryCallback(ref, emu.callbackType.exec, 0x000000, 0xFFFFFF)
    state_pending = false
    fn()
  end, emu.callbackType.exec, 0x000000, 0xFFFFFF)
  wait_left = 0
  coroutine.yield()
  rf.wait(1)
end

function rf.snapshot() local d; in_exec(function() d = emu.createSavestate() end); return d end

function rf.restore(data)
  in_exec(function()
    if not emu.loadSavestate(data) then rf.fail("emu.loadSavestate rejected the state") end
    held = held_table({})
  end)
end

function rf.save_state(path)
  if path:sub(1, 1) ~= "/" then path = rf.HACK .. "/" .. path end
  local d = rf.snapshot()
  local f = assert(io.open(path, "wb"), "cannot write " .. path)
  f:write(d); f:close()
end

function rf.load_state(path)
  if path:sub(1, 1) ~= "/" then path = rf.HACK .. "/" .. path end
  local f = assert(io.open(path, "rb"), "cannot open savestate " .. path)
  local d = f:read("*a"); f:close()
  rf.restore(d)
end

-- ---------------------------------------------------------------------------
-- Entry point
-- ---------------------------------------------------------------------------
function rf.test(name, body)
  -- A second call would replace the first coroutine and only the last test would run (CORE-031).
  if co then rf.fail("rf.test called twice in one script (" .. name .. "): one test per file (CORE-031)"); return end
  rf.load_ram_map()
  print("RF_TEST: " .. name)
  co = coroutine.create(body)
  drive_input()
  emu.addEventCallback(function() frame = frame + 1; resume() end, emu.eventType.endFrame)
end

return rf
