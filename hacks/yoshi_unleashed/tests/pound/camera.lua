-- The camera follows the drop (design/pillars.md "Pound rules" row "Camera"; design/pound.md "Camera";
-- spikes/pound-camera.md): vanilla's camera goes down at most 5 px a frame and the drop 7.94, so in a pound (states
-- 7-12) the hook at $00F823 lets it go 8. In level 0EA (vertical) a shaft 40 tiles deep is cut into the tile buffer;
-- the pair pounds from its top with the camera 40 px above Mario. With the hook Mario's screen Y never passes $7C + 8
-- once the camera follows, he lands on screen (Yoshi's feet above the screen's bottom) and lives. The same drop with
-- the hook's vanilla bytes written back drops him off the bottom of the screen: he dies (vanilla's CODE_00F595), or
-- at least lands off screen, so the test fails without the hook.
-- @timeout 200
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local PRG, BUS = emu.memType.snesPrgRom, emu.memType.snesMemory
local HOOK_PC, VANILLA = 0x007823, { 0xA2, 0x00, 0x8E, 0x04, 0x74 }   -- $00F823 in the SA-1 base
local LEVEL, X, DEPTH = 0x0EA, 32, 40                                -- the shaft: x 16-63, 40 tiles, cement under it
local TARGET = 0x7C                                                 -- vanilla's camera keeps Mario's top here going down

local function s16(v) return v >= 0x8000 and v - 0x10000 or v end

-- a tile into the vertical level's tile buffer at level pixel (x, y): $200 per screen row, +$100 for the right half
-- (SMW-033)
local function vset(x, y, t)
  local tx, ty = x // 16, y // 16
  local i = (ty // 16) * 0x200 + (tx // 16) * 0x100 + (ty % 16) * 16 + tx % 16
  emu.write(0x40C800 + i, t & 0xFF, BUS)
  emu.write(0x41C800 + i, t >> 8, BUS)
end

-- a pound from the shaft's top; returns { impact screen Y or nil, the lowest screen Y once following, died }
local function drop()
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  rf.hold({}, 2)
  rf.write("player_x", X)
  rf.write("player_y", 8)
  rf.write("next_layer1_x", 0)
  rf.write("next_layer1_y", 0)
  local r, n = { low = -999, died = false }, 0
  repeat
    rf.hold({}, 1); n = n + 1
    local sy = s16(rf.read("player_y")) - rf.read("layer1_y")
    if rf.read("pd_state") == yt.PDS.hang and rf.read("pd_timer") == 0 and sy > r.low then r.low = sy end
    if rf.read("pd_state") == yt.PDS.impact then r.impact = sy end
    if rf.read("player_anim") == 9 then r.died = true end
  until r.impact or r.died or n > 150
  return r
end

rf.test("pound: the camera follows the drop down a 40-tile shaft", function()
  yt.enter()
  rf.smw.warp(LEVEL)
  yt.still()
  rf.assert_eq(rf.read("screen_mode") & 1, 1, "level 0EA is not a vertical level")
  rf.assert(rf.read("riding_yoshi") ~= 0, "Yoshi did not come along to level 0EA")
  for y = 0, DEPTH * 16 - 1, 16 do for x = 16, 63, 16 do vset(x, y, 0x25) end end
  for x = 16, 63, 16 do vset(x, DEPTH * 16, yt.SOLID) end

  local hooked = drop()
  rf.assert(not hooked.died, "Mario died in the drop")
  rf.assert(hooked.impact, "the drop never landed")
  rf.assert(hooked.low <= TARGET + 8, string.format("Mario %d px down the screen in the drop (the camera lagged)", hooked.low))
  rf.assert(hooked.impact + 48 < 224, string.format("the impact at screen Y %d: Yoshi's feet off the screen", hooked.impact))
  yt.pound_over()
  yt.still()

  for i, b in ipairs(VANILLA) do emu.write(HOOK_PC + i - 1, b, PRG) end   -- vanilla's camera: the same drop
  local van = drop()
  rf.assert(van.died or (van.impact and van.impact + 48 >= 224), string.format(
    "vanilla's camera kept up too (impact %s, lowest %d): the scene does not test the hook", tostring(van.impact), van.low))
  rf.pass(string.format("hook: lowest screen Y %d in the drop, impact at %d; vanilla camera: %s", hooked.low,
    hooked.impact, van.died and "Mario died" or ("impact at " .. van.impact)))
end)
