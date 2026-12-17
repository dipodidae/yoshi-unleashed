-- The kick (design/pillars.md pillars 4 and 5, rules "Kick cycle", "Cape image"; uberasm/gamemode/flutter.asm): on
-- every kicking frame Yoshi's body is a kick pose (stand-in: his own walk-frame bodies, WRAM $8540 / $85C0 / $8640),
-- 3 frames each, pose 0 on the first kick frame; on the frame after the kicks his own rising body ($8A00) is back. The
-- kick huff ($1DF9 $34, design/sfx.md) plays on the first kick and on every 9-frame loop. With a caped rider the
-- cape image is vanilla's (no cape flap, M0-4c): the flutter (S-CPU gamemode code) never writes $13DF, and the
-- image on every frame of a caped kick jump is the one the same jump shows, from the same snapshot, with S-CPU
-- writes to $13DF blocked.
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local BODY = { 0x8540, 0x85C0, 0x8640 }
local RISING_BODY = 0x8A00                -- Yoshi's frame 5 body (tile $28), vanilla while Mario rises
local SFX_KICK = 0x34
local BWRAM = emu.memType.snesSaveRam     -- SA-1 BW-RAM: cape_image $4013DF (packs/smw/RAM.md) is offset $13DF
local CAPE_IMAGE = 0x13DF

local function pose(t, first) return ((t - first) // 3) % 3 + 1 end

local function kick_jump()
  local snd = yt.listen_sfx()
  local body, cape = {}, {}
  local tr = yt.jump(function() return true end, { each = function(t)
    snd.t = t or -1
    if t then
      body[t] = rf.read("player_gfx_ptrs", 8) + 256 * rf.read("player_gfx_ptrs", 9)
      cape[t] = rf.read("cape_image")
    end
  end })
  snd:stop()
  return tr, body, cape, snd
end

-- Counts the writes to $13DF by each CPU (the vanilla pose code runs on the SA-1, the flutter's gamemode code on the
-- S-CPU); with block, an S-CPU write keeps the old value (MesenCE: a write callback's return value replaces it).
local function watch_cape(block)
  local w = { snes = 0, sa1 = 0, refs = {} }
  for _, cpu in ipairs({ "snes", "sa1" }) do
    local ref = emu.addMemoryCallback(function(_, v)
      w[cpu] = w[cpu] + 1
      if block and cpu == "snes" then return emu.read(CAPE_IMAGE, BWRAM, false) end
    end, emu.callbackType.write, CAPE_IMAGE, CAPE_IMAGE, emu.cpuType[cpu], BWRAM)
    w.refs[#w.refs + 1] = { ref, cpu }
  end
  function w:stop()
    for _, r in ipairs(self.refs) do
      emu.removeMemoryCallback(r[1], emu.callbackType.write, CAPE_IMAGE, CAPE_IMAGE, emu.cpuType[r[2]], BWRAM)
    end
  end
  return w
end

rf.test("flutter: kick poses, kick sound, vanilla cape image", function()
  yt.enter()
  local tr, body, _, snd = kick_jump()
  local n, first, last = yt.frames_in(tr, 2)
  rf.assert(n > 9, "no flutter")
  for t = first, last do
    rf.assert_eq(body[t], BODY[pose(t, first)], string.format("kick frame %d: Yoshi's body source", t))
  end
  rf.assert_eq(body[last + 1], RISING_BODY, "the frame after the kicks: Yoshi's own rising body")
  local sounds = snd:count(0, SFX_KICK, first - 1, last - 1)
  rf.assert_eq(sounds, 1 + (n - 1) // 9, "kick sounds over " .. n .. " kick frames")
  rf.wait(20)
  rf.write("powerup", 2)
  rf.wait(20)
  local snap = rf.snapshot()
  local w = watch_cape(false)
  local ctr, _, cape = kick_jump()
  w:stop()
  local cn, cfirst, clast = yt.frames_in(ctr, 2)
  rf.assert(cn > 9, "a caped rider did not kick")
  rf.assert(w.sa1 > 0, "no SA-1 write to $13DF seen: the watch is not live")
  rf.assert_eq(w.snes, 0, "S-CPU writes to $13DF during a caped kick jump (the flutter flaps the cape)")
  rf.restore(snap)
  local vw = watch_cape(true)
  local vtr, _, vcape = kick_jump()
  vw:stop()
  rf.assert_eq(yt.frames_in(vtr, 2), cn, "the blocked run kicked a different number of frames")
  for t = 0, #ctr.v do
    rf.assert_eq(cape[t], vcape[t], string.format("caped jump frame %d (kicks %d-%d): cape image", t, cfirst, clast))
  end
  rf.pass(string.format("%d kick frames, %d kick sounds; caped: %d kick frames, cape image vanilla on %d frames "
    .. "(%d SA-1 writes, 0 S-CPU)", n, sounds, cn, #ctr.v + 1, w.sa1))
end)
