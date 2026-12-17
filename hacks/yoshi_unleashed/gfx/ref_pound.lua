-- Review dumps of a ground pound (not a test suite): per-frame OAM/VRAM/CGRAM from the trigger to the end of the landing,
-- for gfx/pound_review.py's strips (design/pound.md). The dumps hold the player's ROM's pixels: build/ only.
--   PD_POWERUP=1 PD_DIR=right ./rf test yoshi_unleashed gfx/ref_pound.lua
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")
local function dump(name)
  for _, m in ipairs({ { "oam", emu.memType.snesSpriteRam, 544 }, { "vram", emu.memType.snesVideoRam, 0x10000 },
                       { "cgram", emu.memType.snesCgRam, 512 } }) do
    local f = assert(io.open(string.format("%s/%s.%s", rf.OUT, name, m[1]), "wb"))
    local t = {}
    for i = 0, m[3] - 1 do t[#t + 1] = string.char(emu.read(i, m[2], false)) end
    f:write(table.concat(t)); f:close()
  end
end
rf.test("ref: pound dumps", function()
  yt.enter()
  rf.write("powerup", tonumber(os.getenv("PD_POWERUP") or "1"))
  rf.hold({ "right" }, 40)
  yt.still()
  local dir = os.getenv("PD_DIR") or "right"
  rf.hold({ dir }, 6)
  yt.still()
  local y0 = rf.read("player_y")
  rf.hold({ "b" }, 20)
  yt.hold_until_pound({ "down" }, 30)
  local log = assert(io.open(rf.OUT .. "/frames.txt", "w"))
  for f = 1, 70 do
    rf.hold({}, 1)
    dump(string.format("f%02d", f))
    log:write(string.format("f%02d state=%d shown=%d y=%d air=%d\n", f, rf.read("pd_state"), rf.read("pd_shown"),
      rf.read("player_y"), rf.read("player_in_air")))
    if f > 30 and rf.read("pd_state") == 0 then break end
  end
  log:close()
  rf.pass()
end)
