-- The drawn frames (design/pillars.md pillar 13; design/pound.md "The drop pose and the squash"; gfx/src/yoshi_pound.md):
-- at every room load uberasm/level/pound_gfx.asm copies the `yoshipound` sheet's 6 used tiles of each row into WRAM
-- ($7E0C00 the top rows, $7E0D00 the bottom rows), byte for byte as built. In a pound, every frame whose draw shows
-- state 6 or 7 (the flip's end, the hang, the drop and the impact frame) points Yoshi's head at "look" (his pupil
-- down) and his body at vanilla's rising body (the leg straight down); every frame whose draw shows states 8-11 (the
-- frame after the impact through the squash, his squat, the impact's hold too) at "shut" and "flat"; the recovery
-- (state 12) and after are
-- his own frames again. The NMI uploads them: OBJ $06 / $08 (his head and body) hold those pixels in the hang and in
-- the squash.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local WRAM, V = emu.memType.snesWorkRam, emu.memType.snesVideoRam
local TOP, BOT, BYTES = 0x0C00, 0x0D00, 192
local LOOK, SHUT, FLAT = 0x00, 0x40, 0x80            -- sheet tiles $00, $02, $04 (32 bytes a tile)
local RISE = 0x8A00                                  -- vanilla's rising body (frame 5, tile $28)

local function sheet(name)
  local f = assert(io.open(rf.HACK .. "/build/gfx/" .. name .. ".bin", "rb"))
  local d = f:read("a")
  f:close()
  return d
end

local function wram(a, n)
  local t = {}
  for i = 0, n - 1 do t[#t + 1] = string.char(emu.read(a + i, WRAM, false)) end
  return table.concat(t)
end

local function vram_row(obj)                         -- 2 OBJ tiles from `obj` as 64 bytes
  local base, t = (0x6000 + obj * 16) * 2, {}
  for i = 0, 63 do t[#t + 1] = string.char(emu.read(base + i, V, false)) end
  return table.concat(t)
end

local function word(i) return rf.read("player_gfx_ptrs", i) + 256 * rf.read("player_gfx_ptrs", i + 1) end

-- Yoshi's head and body DynGfxTilePtr: top rows at slots 3, 4; bottom rows 10 bytes on
local function ptrs() return { head = word(6), head_bot = word(16), body = word(8), body_bot = word(18) } end

local function is(p, head, head_bot, body, body_bot)
  return p.head == head and p.head_bot == head_bot and p.body == body and p.body_bot == body_bot
end

local function ours(a) return a < 0x2000 end         -- vanilla's frames are all at $7E2000 and above

rf.test("pound: Yoshi looks down in the drop, shuts his eye and flattens his shoe in the squash", function()
  local bin = sheet("yoshi_pound")
  rf.assert_eq(#bin, 1024, "the yoshipound sheet: 2 rows of 16 tiles")
  yt.enter()
  rf.assert(wram(TOP, BYTES) == bin:sub(1, BYTES), "WRAM $7E0C00 is not the sheet's top rows")
  rf.assert(wram(BOT, BYTES) == bin:sub(0x201, 0x200 + BYTES), "WRAM $7E0D00 is not the sheet's bottom rows")
  rf.assert(wram(TOP + LOOK, 64) ~= wram(0x8500, 64) and wram(TOP + SHUT, 64) ~= wram(0x8500, 64)
    and wram(BOT + FLAT, 64) ~= wram(0x8B40, 64), "a drawn frame is vanilla's block unchanged")

  rf.hold({ "right" }, 40)
  yt.still()
  rf.assert(not ours(ptrs().head) and not ours(ptrs().body), "Yoshi stands in a drawn frame before any pound")
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  local prev, n, drop, squash, after, impact = rf.read("pd_state"), 0, 0, 0, 0, nil
  local hang_vram, squash_vram
  repeat
    rf.hold({}, 1); n = n + 1
    local st, p = rf.read("pd_state"), ptrs()
    local what = string.format("%d frames after the trigger (the draw showed state %d)", n, prev)
    if prev >= 1 and prev <= 5 then
      -- the flip's steps (tests/pound/flip.lua)
    elseif prev == 6 or prev == 7 then
      drop = drop + 1
      rf.assert(is(p, TOP + LOOK, BOT + LOOK, RISE, RISE + 0x200), string.format(
        "the drop pose %s: head $%04X/$%04X body $%04X/$%04X", what, p.head, p.head_bot, p.body, p.body_bot))
      if st == yt.PDS.hang and drop == 6 then
        hang_vram = { vram_row(0x06), vram_row(0x16), vram_row(0x08), vram_row(0x18) }
      end
      if st == yt.PDS.impact then impact = n end
    elseif prev >= 8 and prev <= 11 then
      squash = squash + 1
      rf.assert(is(p, TOP + SHUT, BOT + SHUT, TOP + FLAT, BOT + FLAT), string.format(
        "the squash %s: head $%04X/$%04X body $%04X/$%04X", what, p.head, p.head_bot, p.body, p.body_bot))
      if squash == 3 then squash_vram = { vram_row(0x06), vram_row(0x16), vram_row(0x08), vram_row(0x18) } end
    else
      after = after + 1
      rf.assert(not ours(p.head) and not ours(p.body), string.format(
        "Yoshi still in a drawn frame %s: head $%04X body $%04X", what, p.head, p.body))
    end
    prev = st
  until (st == 0 and after >= 8) or n > 200
  rf.assert(impact, "no impact frame in the drop pose")
  rf.assert(drop >= 2 + 8 + 1, "the drop pose ran " .. drop .. " frames (the flip's end, the hang, the drop)")
  rf.assert_eq(squash, 5 + 3, "frames in the squash (states 8, 9, 10, 11, 11 and the impact's 3-frame hold)")
  local want_hang = { wram(TOP + LOOK, 64), wram(BOT + LOOK, 64), wram(RISE, 64), wram(RISE + 0x200, 64) }
  local want_squash = { wram(TOP + SHUT, 64), wram(BOT + SHUT, 64), wram(TOP + FLAT, 64), wram(BOT + FLAT, 64) }
  local rows = { "head top", "head bottom", "body top", "body bottom" }
  for i = 1, 4 do
    rf.assert(hang_vram[i] == want_hang[i], "VRAM in the hang: Yoshi's " .. rows[i] .. " is not the drop pose")
    rf.assert(squash_vram[i] == want_squash[i], "VRAM in the squash: Yoshi's " .. rows[i] .. " is not the squash")
  end
  rf.pass(string.format("drop pose %d frames (impact on frame %d), squash %d, then his own frames", drop, impact, squash))
end)
