-- Aim, then throw (design/pillars.md pillar 8; design/eggs.md "Aiming and throwing", "Hold and throw"): on Yoshi, A
-- takes the front egg (the line count drops on the press frame) and it rises into his raised hand through the
-- wind-up, closer to the pitcher's set on every frame and there when the aim, with its cursor 48 px out from the
-- release point, is up on the 6th frame (the press is the 1st; the PPU shows the cursor tile one frame later); A again
-- launches the egg from the release point 4 frames later at 7.9 px a frame (within 0.2) on a line through the cursor
-- (within 4 px); A in the 12 frames after a throw brings no egg up then, but the next egg comes up when they end; Y
-- puts the held egg back at the end of the line and the tongue stays in; so does Down held 8 frames (not 7).
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local CURSOR_TILE = 0x69                    -- page 0, its 4 flipped quarters (shared/eggs.asm !eg_cursor_tile)

local function s8(v) return v >= 0x80 and v - 0x100 or v end
local function centre(slot) local x, y = yt.sprite_xy(slot); return x + 8, y + 8 end

local function stop()
  local n = 0
  repeat rf.wait(1); n = n + 1; rf.assert(n < 120, "Mario never stopped")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0
end

local function idle()
  local n = 0
  while rf.read("eg_aim") ~= yt.EGA.idle do rf.wait(1); n = n + 1; rf.assert(n < 30, "the aim never went idle") end
end

rf.test("eggs: A aims, A throws through the cursor, Y and Down cancel", function()
  yt.enter()
  for k = 1, 4 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.hold({ "right" }, 60)
  stop()

  local front = yt.eggs(yt.EGS.line)[1].slot
  rf.hold({ "a" }, 1)
  rf.assert_eq(rf.read("spr_c2", front), yt.EGS.held, "the front egg's state on the press frame")
  rf.assert_eq(rf.read("eg_count"), 3, "eggs in the line on the press frame")
  local function from_set()
    local sx, sy = yt.egg_at(yt.SET_DX, yt.SET_DY)
    local ex, ey = yt.sprite_xy(front)
    local yx, yy = yt.yoshi_xy()
    return math.abs(ex - sx) + math.abs(ey - sy), ex - yx, ey - yy
  end
  local d0 = from_set()
  rf.assert(d0 >= 8, "the egg jumped to the set on the press frame (" .. d0 .. " px off)")
  for f = 2, 5 do
    rf.wait(1)
    local d = from_set()
    rf.assert(d < d0, string.format("wind-up frame %d: the egg %d px from the set (was %d)", f, d, d0))
    d0 = d
  end
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.windup, "the aim state on the 5th frame")
  rf.wait(1)
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.aim, "the aim state on the 6th frame")
  local d, dx, dy = from_set()
  rf.assert(d == 0, string.format("the held egg at (%d,%d) from Yoshi when the cursor comes up, want (%d,%d)", dx, dy,
    yt.SET_DX, yt.SET_DY))
  local cx, cy = yt.release_centre()
  local d = math.sqrt((rf.read("eg_cx") - cx) ^ 2 + (rf.read("eg_cy") - cy) ^ 2)
  rf.assert(math.abs(d - 48) <= 1.5, string.format("the first cursor is %.1f px from the release point, want 48", d))
  rf.wait(1)
  rf.assert_eq(#yt.oam_tiles(CURSOR_TILE, 0), 4, "cursor quarters in OAM on the 7th frame")
  rf.wait(5)
  cx, cy = yt.release_centre()
  d = math.sqrt((rf.read("eg_cx") - cx) ^ 2 + (rf.read("eg_cy") - cy) ^ 2)
  rf.assert(math.abs(d - 72) <= 1.5, string.format("the cursor is %.1f px from the release point, want 72", d))

  local slot, frames = yt.throw()
  rf.assert_eq(frames, 4, "frames from the second press to the launch")
  local kx, ky = rf.read("eg_cx"), rf.read("eg_cy")
  local p0x, p0y = centre(slot)
  local rx, ry = yt.release_centre()
  rf.assert(p0x == rx and p0y == ry, string.format("the egg left from (%d,%d), want the release point (%d,%d)", p0x, p0y, rx, ry))
  local vx, vy = s8(rf.read("spr_x_speed", slot)), s8(rf.read("spr_y_speed", slot))
  local speed = math.sqrt(vx * vx + vy * vy) / 16
  rf.assert(math.abs(speed - 7.9) <= 0.2, string.format("throw speed %.2f px a frame", speed))
  rf.press({ "a" }, 1, 0)                   -- in the recovery: no new aim yet, the press waits for its end
  rf.assert(rf.read("eg_aim") == yt.EGA.recover and rf.read("eg_held") == 0, "A started an aim during the recovery")
  rf.wait(2)
  local p1x, p1y = centre(slot)
  local lx, ly = p1x - p0x, p1y - p0y
  local miss = math.abs((kx - p0x) * ly - (ky - p0y) * lx) / math.sqrt(lx * lx + ly * ly)
  rf.assert(miss <= 4, string.format("the egg's line passes %.1f px from the cursor", miss))
  local n = 0
  while rf.read("eg_aim") == yt.EGA.recover do rf.wait(1); n = n + 1; rf.assert(n < 14, "the recovery never ended") end
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.windup, "the next egg after the recovery (A pressed in it)")
  rf.hold({ "y" }, 1)                       -- put it back
  idle()

  front = yt.eggs(yt.EGS.line)[1].slot
  yt.aim()
  local yslot = rf.read("yoshi_slot") - 1
  rf.hold({ "y" }, 1)
  rf.assert_eq(rf.read("spr_c2", front), yt.EGS.line, "Y: the egg's state")
  rf.assert_eq(rf.read("spr_1594", front), rf.read("eg_count"), "Y: the egg's line position (the end)")
  rf.assert_eq(rf.read("eg_count"), 3, "Y: eggs in the line")
  rf.assert_eq(rf.read("eg_aim"), yt.EGA.idle, "Y: the aim state")
  for _ = 1, 20 do
    rf.wait(1)
    rf.assert_eq(rf.read("spr_1594", yslot), 0, "the tongue came out on the cancelling Y")
  end

  front = yt.eggs(yt.EGS.line)[1].slot
  yt.aim()
  rf.hold({ "down" }, 7)
  rf.assert_eq(rf.read("spr_c2", front), yt.EGS.held, "7 frames of Down cancelled")
  rf.hold({ "down" }, 1)
  rf.assert_eq(rf.read("spr_c2", front), yt.EGS.line, "8 frames of Down did not cancel")
  rf.assert_eq(rf.read("eg_count"), 3, "Down: eggs in the line")
  rf.assert(rf.read("riding_yoshi") ~= 0, "Mario got off Yoshi")
  rf.pass()
end)
