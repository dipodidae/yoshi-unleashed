-- core/lua/gfx.lua : dump what the PPU shows, for the leak detector (./rf leakcheck). Ported from HUSH.
--   local gfx = require("gfx"); gfx.snap("title")  -> <RF_OUT>/<name>.{vram,cgram,oam,png}
-- Memory types: MesenCE 2.2.1 LuaDocumentation.json (snesVideoRam / snesCgRam / snesSpriteRam).
local rf = require("rf")
local gfx = {}

local function dump(path, memtype, size)
  local f = assert(io.open(path, "wb"))
  local buf = {}
  for i = 0, size - 1 do
    buf[#buf + 1] = string.char(emu.read(i, memtype, false))
    if #buf == 4096 then f:write(table.concat(buf)); buf = {} end
  end
  if #buf > 0 then f:write(table.concat(buf)) end
  f:close()
end

function gfx.snap(name)
  local base = rf.OUT .. "/" .. name
  dump(base .. ".vram", emu.memType.snesVideoRam, 0x10000)
  dump(base .. ".cgram", emu.memType.snesCgRam, 0x200)
  dump(base .. ".oam", emu.memType.snesSpriteRam, 0x220)
  rf.screenshot(name)
end

return gfx
