-- Smoke: our SFX (design/sfx.md, music/1DF9, music/1DFC) are in the ROM and the SPC plays them. Cold boot to the
-- title screen, then for each SFX write its ID to the sound port mirror and watch the SPC side (as
-- hacks/screwloose/tests/smoke/sfx.lua does, SMW-056/057): ARAM $20+2*ch high byte = AddmusicK's SFX pointer for
-- channel ch (0 = idle, asm/main.asm !ChSFXPtrs); DSP ch*$10 + 4 = SRCN (sample), + 8 = ENVX; DSP $3D = NON, the
-- voices playing noise. 1DF9 SFX play on channel 6, 1DFC on 7 (asm/UserDefines.asm). SRCN by SFX instrument
-- (asm/InstrumentData.asm SFXInstrumentTable byte 4): @5 $08, @7 $06, @18 $02; @6 is logged, not checked; a noise
-- SFX (@1,17) must turn its voice's NON bit on. While ours runs the test sets
-- !ProtectSFX6/7 (ARAM $038A/$038B) so the title demo's own SFX cannot cut it. One SFX tick is about 9.1 ms (SMW-054).
-- @timeout 90
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local TITLE = 7
local ARAM, DSP = emu.memType.spcRam, emu.memType.spcDspRegisters

local SFX = {
  { port = "sfx_1df9", id = 0x2F, ch = 6, srcn = 0x06, lo = 1, hi = 6,  name = "aim tick", file = "1DF9/Egg aim tick.txt" },
  { port = "sfx_1df9", id = 0x30, ch = 6, srcn = 0x08, lo = 5, hi = 16, name = "throw", file = "1DF9/Egg throw.txt" },
  { port = "sfx_1df9", id = 0x31, ch = 6, srcn = 0x02, lo = 5, hi = 16, name = "ricochet 1", file = "1DF9/Egg ricochet 1.txt" },
  { port = "sfx_1df9", id = 0x32, ch = 6, srcn = 0x02, lo = 5, hi = 16, name = "ricochet 2", file = "1DF9/Egg ricochet 2.txt" },
  { port = "sfx_1df9", id = 0x33, ch = 6, srcn = 0x02, lo = 6, hi = 18, name = "ricochet 3", file = "1DF9/Egg ricochet 3.txt" },
  { port = "sfx_1dfc", id = 0x38, ch = 7, srcn = nil,  lo = 3, hi = 14, name = "egg up", file = "1DFC/Egg up.txt" },
  { port = "sfx_1dfc", id = 0x39, ch = 7, srcn = 0x06, lo = 5, hi = 14, name = "break", file = "1DFC/Egg break.txt" },
  { port = "sfx_1dfc", id = 0x3A, ch = 7, srcn = 0x02, lo = 9, hi = 24, name = "stars", file = "1DFC/Egg stars.txt" },
  { port = "sfx_1dfc", id = 0x3B, ch = 7, srcn = nil,  lo = 3, hi = 14, name = "egg down", file = "1DFC/Egg down.txt" },
  { port = "sfx_1dfc", id = 0x3D, ch = 7, srcn = 0x06, lo = 3, hi = 10, name = "egg empty", file = "1DFC/Egg empty.txt" },
  { port = "sfx_1df9", id = 0x34, ch = 6, srcn = nil,  lo = 2, hi = 7,  name = "kick huff", noise = true, file = "1DF9/Flutter kick.txt" },
  { port = "sfx_1df9", id = 0x35, ch = 6, srcn = 0x08, lo = 5, hi = 14, name = "extended", file = "1DF9/Flutter extended.txt" },
  { port = "sfx_1dfc", id = 0x3C, ch = 7, srcn = 0x02, lo = 9, hi = 24, name = "perfect", file = "1DFC/Flutter perfect.txt" },
  { port = "sfx_1df9", id = 0x37, ch = 6, srcn = 0x08, lo = 6, hi = 16, name = "pound flip", file = "1DF9/Pound flip.txt" },
  { port = "sfx_1df9", id = 0x38, ch = 6, srcn = 0x0B, lo = 18, hi = 28, name = "pound thud", file = "1DF9/Pound thud.txt" },
}

-- Every note that keys on must be 5 SFX ticks or longer: AddmusicK keys a voice off when the note's timer reaches 2
-- (asm/main.asm .noPitchSlide), so a note sounds for its length minus 2 ticks and a 2-tick note never sounds (the
-- aim tick at 2 ticks stayed at ENVX 0). Read from the MML: `x=N` notes, and hex segments `len [vol] note` or
-- `len [vol] $DD ...` (a slide with key-on); `$EB` segments go on without a key-on.
local function short_notes(file)
  local f = assert(io.open(os.getenv("RF_HACK_DIR") .. "/music/" .. file, "r"))
  local bad = {}
  for line in f:lines() do
    line = line:gsub(";.*", "")
    for n in line:gmatch("[a-g][+-]?=(%d+)") do
      if tonumber(n) < 5 then bad[#bad + 1] = "=" .. n end
    end
    local b = {}
    for h in line:gmatch("%$(%x%x)") do b[#b + 1] = tonumber(h, 16) end
    if #b >= 2 and b[1] < 0x80 then
      local nxt = b[2] < 0x80 and b[3] or b[2]
      if nxt and (nxt == 0xDD or (nxt >= 0x80 and nxt < 0xDA)) and b[1] < 5 then
        bad[#bad + 1] = string.format("$%02X", b[1])
      end
    end
  end
  f:close()
  return bad
end

local PROTECT = { [6] = 0x038A, [7] = 0x038B }
local function protect(ch, on) emu.write(PROTECT[ch], on and 1 or 0, ARAM) end
local function live(ch) return emu.read(0x21 + 2 * ch, ARAM, false) ~= 0 end

-- one try: nil if the SFX played as expected, else what went wrong (the title demo's own SFX can start on the same
-- frame as ours and take the channel: SMW-057)
local function try(s)
  local w = 0
  while live(s.ch) do rf.wait(1); w = w + 1; rf.assert(w < 120, s.name .. ": channel busy before the test") end
  rf.write(s.port, s.id)
  local start, frames, envx, srcns, noise = nil, 0, 0, {}, false
  for f = 1, 120 do
    rf.wait(1)
    if live(s.ch) then
      if not start then start = f; protect(s.ch, true) end
      frames = frames + 1
      envx = math.max(envx, emu.read(s.ch * 16 + 8, DSP, false))
      srcns[emu.read(s.ch * 16 + 4, DSP, false)] = true
      if (emu.read(0x3D, DSP, false) >> s.ch) & 1 == 1 then noise = true end
    elseif start then
      break
    end
  end
  protect(s.ch, false)
  local seen = {}
  for k in pairs(srcns) do seen[#seen + 1] = string.format("$%02X", k) end
  rf.log(string.format("%-10s $%02X ch%d: %2d frames, envx max %3d, samples %s%s", s.name, s.id, s.ch, frames, envx,
    table.concat(seen, " "), noise and ", noise" or ""))
  if not (start ~= nil and start <= 4) then return string.format("%s ($%02X): the SPC did not start it", s.name, s.id) end
  if frames < s.lo or frames > s.hi then
    return string.format("%s: played %d frames, expected %d-%d", s.name, frames, s.lo, s.hi)
  end
  if envx == 0 then return s.name .. ": the voice stayed silent" end
  if s.srcn and not srcns[s.srcn] then
    return string.format("%s: channel %d never used sample $%02X", s.name, s.ch, s.srcn)
  end
  if s.noise and not noise then return s.name .. ": its voice never played noise" end
end

local function play(s)
  local bad = short_notes(s.file)
  rf.assert(#bad == 0, string.format("%s: notes under 5 SFX ticks never sound: %s", s.file, table.concat(bad, " ")))
  local err
  for _ = 1, 3 do
    err = try(s)
    if not err then return end
  end
  rf.assert(false, err)
end

rf.test("sfx: our egg, flutter and pound SFX play on the SPC", function()
  local f = 0
  while rf.read("game_mode") ~= TITLE do
    rf.wait(1); f = f + 1
    rf.assert(f <= 900, "no title screen within 900 frames")
  end
  rf.wait(120)
  for _, s in ipairs(SFX) do play(s) end
  rf.pass()
end)
