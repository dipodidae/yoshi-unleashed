-- The egg art (design/eggs.md "Egg art"): the eggs are vanilla's Yoshi egg and shell piece (human at the gate,
-- 2026-12-16). In a room whose SP3 is GFX13 (every sprite set Yoshi plays in) our level init leaves page 1 alone: OBJ
-- $100/$101/$110/$111 and $16F are what UploadSpriteGFX put there, and the eggs draw $100 in palettes 5/2/4. In a
-- switch palace's switch room (SP3 GFX0D, whose flat switch draws $100) the eggs draw $102, which holds a copy of
-- vanilla's egg taken in the GFX13 room, with its shell piece at $16F; in a castle (SP3 GFX12) the carried eggs are
-- not drawn (!eg_gfx_tile $FF: no page-1 tile where an egg stands, and a broken egg leaves no shell pieces); the
-- cursor quarter is at OBJ $069 in all. Also shoots the scenes for the human's review
-- (build/test-results/eggs_art/*.png): green, yellow and red eggs in the line, the aim, an egg breaking.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local V = emu.memType.snesVideoRam
local AFTER_SPRITE_GFX = 0x00A5BC     -- GM12: the instruction after `JSR UploadSpriteGFX` (SMWDisX bank_00.asm:4867)

local function sheet(name)
  local f = assert(io.open(rf.HACK .. "/build/gfx/" .. name .. ".bin", "rb"))
  local d = f:read("a")
  f:close()
  return d
end

local function tile(obj)                 -- OBJ tile `obj` as 32 bytes
  local base, t = (0x6000 + obj * 16) * 2, {}
  for i = 0, 31 do t[#t + 1] = string.char(emu.read(base + i, V, false)) end
  return table.concat(t)
end

local EGG = { 0x100, 0x101, 0x110, 0x111 }
local SHELL = 0x16F

-- page 1's egg and shell tiles as the vanilla upload left them, taken on every room load before our level init ran
local loads, at_upload = 0, {}
emu.addMemoryCallback(function()
  loads = loads + 1
  for _, o in ipairs(EGG) do at_upload[o] = tile(o) end
  at_upload[SHELL] = tile(SHELL)
  at_upload[0x102] = tile(0x102)
end, emu.callbackType.exec, AFTER_SPRITE_GFX, AFTER_SPRITE_GFX)

local function blank(t) return t == string.rep("\0", 32) end

rf.test("eggs: vanilla's egg and shell where Yoshi plays, a copy in the switch rooms, our cursor everywhere", function()
  local cursor = sheet("egg_cursor")
  yt.enter()
  rf.assert(loads > 0, "the sprite GFX upload ($00A5B9) never ran: the test's hook point moved")
  rf.assert_eq(rf.read("eg_gfx_tile"), 0x00, "the egg tile in level 105")
  local vanilla = {}
  for _, o in ipairs(EGG) do
    vanilla[o] = tile(o)
    rf.assert(vanilla[o] == at_upload[o], string.format("OBJ $%03X changed after the sprite GFX upload in level 105", o))
    rf.assert(not blank(vanilla[o]), string.format("OBJ $%03X is blank in level 105", o))
  end
  vanilla[SHELL] = tile(SHELL)
  rf.assert(vanilla[SHELL] == at_upload[SHELL], "OBJ $16F (the shell piece) changed after the sprite GFX upload")
  rf.assert(tile(0x069) == cursor:sub(1, 32), "OBJ $069 is not our cursor quarter in level 105")

  for k = 1, 3 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 70)
  yt.settle()
  local line = yt.eggs(yt.EGS.line)
  rf.write("spr_1528", 1, line[2].slot)
  rf.write("spr_1528", 2, line[3].slot)
  rf.wait(4)                                                       -- the PPU shows a frame's tiles a frame later
  rf.screenshot("line_colours")
  local pals = {}
  for _, t in ipairs(yt.oam_tiles(0x00, 1)) do pals[(t.attr >> 1) & 7] = true end
  rf.assert(pals[5] and pals[2] and pals[4], "the line does not draw OBJ $100 in palettes 5, 2 and 4")
  yt.aim()
  rf.wait(14)
  rf.screenshot("aim")
  local yx, yy = yt.yoshi_xy()
  for y = yy - 48, yy + 16, 16 do yt.block(yx + 64, y) end        -- a wall to break on
  local slot = yt.throw(yt.yi_angle(1, 0))
  rf.write("spr_1570", 3, slot)                                    -- 3 ricochets already: the wall breaks it
  local n = 0
  while yt.is_egg(slot) do rf.wait(1); n = n + 1; rf.assert(n < 30, "the egg did not break on the wall") end
  local shells = 0
  for i = 0, 11 do if rf.read("minext_num", i) == 3 then shells = shells + 1 end end
  rf.assert_eq(shells, 4, "shell pieces from an egg broken in level 105")
  rf.wait(3)
  rf.screenshot("break")

  rf.assert(#yt.eggs(yt.EGS.line) >= 1, "no eggs left to carry into the switch palace")
  rf.smw.warp(0x0CA)                                               -- the Yellow Switch Palace's switch room: GFX0D
  yt.settle()
  rf.wait(4)
  rf.screenshot("palace")
  rf.assert_eq(rf.read("eg_gfx_tile"), 0x02, "the egg tile in the switch room")
  for i, o in ipairs({ 0x102, 0x103, 0x112, 0x113 }) do
    rf.assert(tile(o) == vanilla[EGG[i]], string.format("OBJ $%03X is not the copy of vanilla's egg in the switch room", o))
  end
  rf.assert(tile(0x100) == at_upload[0x100], "OBJ $100 changed in the switch room: the flat switch draws it")
  rf.assert(tile(SHELL) == vanilla[SHELL], "OBJ $16F is not the copy of vanilla's shell piece in the switch room")
  rf.assert(#yt.oam_tiles(0x02, 1) >= 1, "no egg drawn with OBJ $102 in the switch room")
  rf.assert_eq(#yt.oam_tiles(0x00, 1), 0, "an egg still drawn with OBJ $100 in the switch room")

  rf.smw.warp(0x101)                                               -- Iggy's Castle: SP3 is GFX12
  yt.settle()
  rf.wait(4)
  for _, o in ipairs(EGG) do
    rf.assert(tile(o) == at_upload[o], string.format("OBJ $%03X changed in a castle (SP3 GFX12)", o))
  end
  rf.assert(tile(0x069) == cursor:sub(1, 32), "OBJ $069 is not our cursor quarter in the castle")
  rf.assert_eq(rf.read("eg_gfx_tile"), 0xFF, "the egg tile in a room with no egg tiles")
  local carried = #yt.eggs(yt.EGS.line)
  rf.assert(carried >= 1, "no eggs came along into the castle room")
  local OAM = emu.memType.snesSpriteRam
  local function page1_at(sx, sy)                  -- any page-1 OAM tile at screen (sx, sy +- 2)
    for k = 0, 127 do
      local x, y = emu.read(k * 4, OAM, false), emu.read(k * 4 + 1, OAM, false)
      local a = emu.read(k * 4 + 3, OAM, false)
      if (a & 1) == 1 and x == sx and math.abs(y - sy) <= 2 then return emu.read(k * 4 + 2, OAM, false) end
    end
  end
  for _, e in ipairs(yt.eggs(yt.EGS.line)) do
    local ex, ey = yt.sprite_xy(e.slot)
    local t = page1_at((ex - rf.read("layer1_x")) & 0xFF, ey - rf.read("layer1_y"))
    rf.assert(t == nil, string.format("an egg drawn with the castle's OBJ $1%02X", t or 0))
  end

  -- an egg that breaks there: the crack, no shell pieces (vanilla's minor extended sprite $03 draws OBJ $16F, the
  -- castle's own tile there)
  rf.hold({ "right" }, 30)
  yt.settle()
  local cx, cy = yt.yoshi_xy()
  for y = cy - 48, cy + 16, 16 do yt.block(cx + 64, y) end
  yt.aim()
  local slot2 = yt.throw(yt.yi_angle(1, 0))
  rf.write("spr_1570", 3, slot2)                   -- 3 ricochets already: the wall breaks it
  local m
  shells, m = 0, 0
  while yt.is_egg(slot2) do rf.wait(1); m = m + 1; rf.assert(m < 30, "the egg did not break in the castle") end
  for i = 0, 11 do if rf.read("minext_num", i) == 3 then shells = shells + 1 end end
  rf.assert_eq(shells, 0, "shell pieces from an egg broken in a room with no egg tiles")
  rf.pass()
end)
