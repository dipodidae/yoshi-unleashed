-- Yoshi's pitcher pose (design/eggs.md "Hold and throw", the frame list): his dynamic head and body slots
-- (DynGfxTilePtr+6 / +$10 head, +8 / +$12 body: packs/smw/RAM.md player_gfx_ptrs) show the pitcher sheet, copied to
-- WRAM at !eg_pitch_buf ($7E0100, 2 KiB: sources $0100-$08FF), in five frames: reach (WINDUP's last 3 frames), set
-- (AIM and the throwing press), swing (the 2 frames after it), release (the 3rd), follow (RECOVER's first 6); outside
-- them his own plain head ($8500) and body. Standing, each frame has its own head and a body from the sheet, each
-- bottom row $200 after its top, the same facing either way (the OAM flips them); walking, the head poses and his legs
-- stay vanilla's. A kill inside the follow (a Goomba close by) freezes RECOVER's timer for the hitstop, and the follow
-- holds through the frozen frames. In the hand the egg is at the frame list's points (S, the swing's two, release).
-- Through a turn while aiming the held egg stays at one place on his head's picture as the PPU draws them, on every
-- frame (it flips with his own facing, halfway through the turn: fails mirrored by Mario's `$76`), and the cursor
-- changes side once (it jumped twice when its angle took Mario's facing and its origin Yoshi's).
-- Without the pitcher frames (!eg_pitcher = 0, the public export; design/eggs.md "Throw pose", E-8b) none of that
-- exists: the test then checks the stand-in instead, see pose_snout below.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local PLAIN = 0x8500
local FRAMES = { "reach", "set", "swing", "release", "follow" }
-- the egg's top-left from Yoshi (facing right) in the frame list: the set, then by THROW timer after it counted
local POINT = { set = { yt.SET_DX, yt.SET_DY }, [3] = { 10, -13 }, [2] = { 12, -15 }, [1] = { 20, -14 } }
local SR = emu.memType.snesSpriteRam

local function ptr(i) return rf.read("player_gfx_ptrs", i) + 256 * rf.read("player_gfx_ptrs", i + 1) end
local function in_sheet(p) return p >= 0x0100 and p < 0x0900 end

-- the frame the list wants for this frame's state (nil: Yoshi's own)
local function wanted(aim, timer)
  if aim == yt.EGA.windup then return timer < 4 and "reach" or nil end
  if aim == yt.EGA.aim then return "set" end
  if aim == yt.EGA.throw then return timer >= 4 and "set" or timer >= 2 and "swing" or "release" end
  if aim == yt.EGA.recover and timer >= 7 then return "follow" end
end

-- this frame's head and body against the list; seen[frame] = { head, body, frames, frozen }
local function check(seen, walking, what)
  local aim, timer = rf.read("eg_aim"), rf.read("eg_timer")
  local ht, hb, bt, bb = ptr(6), ptr(16), ptr(8), ptr(18)
  local fr = wanted(aim, timer)
  local at = string.format("%s, aim %d, timer %d", what, aim, timer)
  if not fr then
    if not walking then
      rf.assert_eq(ht, PLAIN, at .. ": head")
      rf.assert(not in_sheet(bt), string.format("%s: body $%04X from the sheet", at, bt))
    end
    return
  end
  rf.assert(in_sheet(ht) and hb == ht + 0x200, string.format("%s: %s head $%04X/$%04X", at, fr, ht, hb))
  if walking then
    rf.assert(not in_sheet(bt), string.format("%s: walking, body $%04X from the sheet", at, bt))
  else
    rf.assert(in_sheet(bt) and bb == bt + 0x200, string.format("%s: %s body $%04X/$%04X", at, fr, bt, bb))
  end
  if fr ~= "reach" and fr ~= "follow" then           -- the egg in the hand (reach: still rising; follow: flying)
    local pt = fr == "set" and POINT.set or POINT[timer]
    local ex, ey = yt.sprite_xy(rf.read("eg_held") - 1)
    local wx, wy = yt.egg_at(pt[1], pt[2])
    local ox, oy = ((ex - wx + 0x8000) & 0xFFFF) - 0x8000, ((ey - wy + 0x8000) & 0xFFFF) - 0x8000   -- (level wraps)
    rf.assert(ox == 0 and oy == 0, string.format("%s: %s, the egg %d,%d px off its point (%d, %d)", at, fr, ox, oy,
      pt[1], pt[2]))
  end
  local s = seen[fr]
  if not s then s = { head = ht, body = bt, frames = 0, frozen = 0 }; seen[fr] = s end
  rf.assert_eq(ht, s.head, at .. ": " .. fr .. "'s head changed")
  if not walking then rf.assert_eq(bt, s.body, at .. ": " .. fr .. "'s body changed") end
  s.frames = s.frames + 1
  if rf.read("sprite_lock") ~= 0 then s.frozen = s.frozen + 1 end
end

-- bring an egg up, aim 10 frames, throw and watch 30 more, checking every frame; opts.walk = a direction held all
-- along, opts.angle = the cursor's angle held through the throw
local function pitch(what, opts)
  opts = opts or {}
  local seen, aiming = {}, 0
  local function step(buttons)
    if rf.read("eg_aim") == yt.EGA.aim then aiming = aiming + 1 end
    check(seen, opts.walk ~= nil, what)
    local b = {}
    for _, k in ipairs(buttons or {}) do b[#b + 1] = k end
    if opts.walk then b[#b + 1] = opts.walk end
    if opts.angle and rf.read("eg_aim") == yt.EGA.throw then rf.write("eg_angle", opts.angle) end
    rf.hold(b, 1)
  end
  step({ "a" })
  local n = 0
  while rf.read("eg_aim") ~= yt.EGA.aim do
    step(); n = n + 1; rf.assert(n < 12, what .. ": no aim after A (eg_aim " .. rf.read("eg_aim") .. ")")
  end
  for _ = 1, 10 do step() end
  step({ "a" })
  for _ = 1, 30 do step() end
  for _, fr in ipairs(FRAMES) do rf.assert(seen[fr], what .. ": the " .. fr .. " frame never showed") end
  rf.assert_eq(seen.reach.frames, 3, what .. ": frames of reach")
  rf.assert_eq(seen.set.frames, aiming + 1, what .. ": frames of set (every aiming frame and the press)")
  rf.assert_eq(seen.swing.frames, 2, what .. ": frames of swing")
  rf.assert_eq(seen.release.frames, 1, what .. ": frames of release")
  return seen
end

-- !eg_pitcher = 0 (design/eggs.md "Throw pose", E-8b): Yoshi's head is his open mouth ($8A40, his tongue-up frame's) from
-- the THROW state until 6 frames into RECOVER (timer >= 12 - 6 + 1), his plain head ($8500) otherwise, standing or
-- walking, never a body from the pitcher sheet; the egg is held at the tip of his snout, (24, 2) from him facing
-- right and 4 - x facing left (by Mario's $76), the release point alike, in AIM and until it leaves in THROW; a kill
-- inside the pose freezes RECOVER's timer and the mouth stays open through the hitstop.
local OPEN = 0x8A40

local function snout_pitch(what, opts)
  opts = opts or {}
  local open, tail, throwing, aiming = 0, 0, 0, 0
  local function check()
    local aim, timer = rf.read("eg_aim"), rf.read("eg_timer")
    local at = string.format("%s, aim %d, timer %d", what, aim, timer)
    local ht, hb, bt = ptr(6), ptr(16), ptr(8)
    local want_open = aim == yt.EGA.throw or (aim == yt.EGA.recover and timer >= 7)
    if want_open then
      rf.assert(ht == OPEN and hb == OPEN + 0x200, string.format("%s: head $%04X/$%04X, want the open mouth $%04X", at, ht, hb, OPEN))
      open = open + 1
      if aim == yt.EGA.recover then tail = tail + 1 end
    else
      rf.assert_eq(ht, PLAIN, at .. ": head")
    end
    rf.assert(not in_sheet(bt), string.format("%s: body $%04X from the pitcher sheet", at, bt))
    local held = rf.read("eg_held")
    if held ~= 0 and (aim == yt.EGA.aim or (aim == yt.EGA.throw and rf.read("spr_c2", held - 1) == yt.EGS.held)) then
      if aim == yt.EGA.aim then aiming = aiming + 1 else throwing = throwing + 1 end
      local ex, ey = yt.sprite_xy(held - 1)
      local wx, wy = yt.egg_at(yt.SET_DX, yt.SET_DY)
      local ox, oy = ((ex - wx + 0x8000) & 0xFFFF) - 0x8000, ((ey - wy + 0x8000) & 0xFFFF) - 0x8000
      rf.assert(ox == 0 and oy == 0, string.format("%s: the egg %d,%d px off the snout's tip (%d, %d)", at, ox, oy, yt.SET_DX, yt.SET_DY))
    end
  end
  local function step(buttons)
    check()
    local b = {}
    for _, k in ipairs(buttons or {}) do b[#b + 1] = k end
    if opts.walk then b[#b + 1] = opts.walk end
    if opts.angle and rf.read("eg_aim") == yt.EGA.throw then rf.write("eg_angle", opts.angle) end
    rf.hold(b, 1)
  end
  step({ "a" })
  local n = 0
  while rf.read("eg_aim") ~= yt.EGA.aim do
    step(); n = n + 1; rf.assert(n < 12, what .. ": no aim after A (eg_aim " .. rf.read("eg_aim") .. ")")
  end
  for _ = 1, 10 do step() end
  step({ "a" })
  for _ = 1, 30 do step() end
  rf.assert(aiming >= 10, what .. ": the egg was never seen held in AIM")
  rf.assert(open > 0, what .. ": the open mouth never showed")
  return { open = open, tail = tail }
end

local function pose_snout()
  yt.enter()
  for k = 1, 4 do rf.assert(yt.feed(), "swallow " .. k) end
  yt.settle()
  local right = snout_pitch("standing, facing right")
  rf.assert_eq(right.tail, 6, "RECOVER frames with the open mouth")

  rf.hold({ "left" }, 2)
  rf.wait(20)
  yt.settle()
  rf.assert_eq(rf.read("player_dir"), 0, "Mario faces left")
  local left = snout_pitch("standing, facing left")
  rf.assert_eq(left.open, right.open, "frames of open mouth facing left")

  rf.hold({ "right" }, 2)
  rf.wait(20)
  yt.settle()
  local walk = snout_pitch("walking right", { walk = "right" })
  rf.assert_eq(walk.tail, 6, "RECOVER frames with the open mouth, walking")
  rf.wait(30)
  yt.settle()

  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + 56, yy + 16)    -- close: the kill comes inside the pose
  local rx, ry = yt.release_centre()
  local hit = snout_pitch("a close kill", { angle = yt.yi_angle(yx + 56 + 8 - rx, yy + 24 - ry) })
  rf.assert_eq(rf.read("spr_status", g), 2, "the close Goomba was not hit")
  rf.assert_eq(hit.tail, 6 + 3, "RECOVER frames with the open mouth around the hitstop (the hit frame and the 3 after it hold the timer)")
  rf.pass()
end

rf.test("eggs: Yoshi pitches the egg in his own frames: reach, set, swing, release, follow", function()
  if not yt.PITCHER then return pose_snout() end
  yt.enter()
  for k = 1, 4 do rf.assert(yt.feed(), "swallow " .. k) end
  yt.settle()

  local right = pitch("standing, facing right")
  rf.assert_eq(right.follow.frames, 6, "frames of follow")
  for i, a in ipairs(FRAMES) do
    for j = i + 1, #FRAMES do
      local b = FRAMES[j]
      rf.assert(right[a].head ~= right[b].head, a .. " and " .. b .. " show the same head")
    end
  end

  rf.hold({ "left" }, 2)                           -- turn round: the frames are the same, the OAM flips them
  rf.wait(20)
  yt.settle()
  rf.assert_eq(rf.read("spr_157c", rf.read("yoshi_slot") - 1), 1, "Yoshi faces left")
  local left = pitch("standing, facing left")
  for _, fr in ipairs(FRAMES) do
    rf.assert_eq(left[fr].head, right[fr].head, fr .. "'s head facing left")
    rf.assert_eq(left[fr].body, right[fr].body, fr .. "'s body facing left")
  end

  rf.hold({ "right" }, 2)
  rf.wait(20)
  yt.settle()
  local walk = pitch("walking right", { walk = "right" })
  for _, fr in ipairs(FRAMES) do rf.assert_eq(walk[fr].head, right[fr].head, fr .. "'s head while walking") end
  rf.wait(30)
  yt.settle()

  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + 56, yy + 16)    -- close: the kill comes inside the follow
  local rx, ry = yt.release_centre()
  local hit = pitch("a close kill", { angle = yt.yi_angle(yx + 56 + 8 - rx, yy + 24 - ry) })
  rf.assert_eq(rf.read("spr_status", g), 2, "the close Goomba was not hit")
  rf.assert_eq(hit.follow.frozen, 4, "follow frames ending frozen (the hit frame and the 3 after it)")
  rf.assert_eq(hit.follow.frames, 6 + 3, "frames of follow around the hitstop (the hit frame is one of the 6)")

  -- a turn while aiming, as the PPU draws it: on every frame the held egg sits at the same place on his head's picture
  -- (OAM tile $06, page 0: his head slot; the egg is the highest page-1 egg tile), mirrored with the head's own flip
  -- (his frames are stored facing left, flipped facing right): (S.x - 10, S.y) from the head's top-left facing right,
  -- the opposite x facing left; and the cursor changes side once, with the head
  rf.wait(20)
  yt.settle()
  rf.assert(yt.feed(), "swallow 5")
  yt.settle()
  yt.aim()
  local ys = rf.read("yoshi_slot") - 1
  local flips, cursor_jumps, turn_frames, last_flip = 0, 0, 0, nil
  local last_rel = rf.read("eg_cx") - yt.yoshi_xy()     -- before the press that turns him
  for f = 1, 30 do
    rf.hold({ "left" }, 1)
    if rf.read("eg_aim") ~= yt.EGA.aim then break end
    local head, egg
    for k = 0, 127 do
      local y = emu.read(k * 4 + 1, SR, false)
      if y < 0xE0 then
        local x, t, a = emu.read(k * 4, SR, false), emu.read(k * 4 + 2, SR, false), emu.read(k * 4 + 3, SR, false)
        if t == 0x06 and (a & 1) == 0 then head = { x = x, y = y, right = (a & 0x40) ~= 0 } end
        if t == rf.read("eg_gfx_tile") and (a & 1) == 1 and (not egg or y < egg.y) then egg = { x = x, y = y } end
      end
    end
    rf.assert(head and egg, "turn frame " .. f .. ": no head or no held egg in OAM")
    local dx, dy = ((egg.x - head.x + 128) & 0xFF) - 128, egg.y - head.y
    local want = head.right and yt.SET_DX - 10 or 10 - yt.SET_DX
    rf.assert(dx == want and dy == yt.SET_DY, string.format("turn frame %d (head facing %s): the egg at (%d,%d) from the head's picture, want (%d,%d)",
      f, head.right and "right" or "left", dx, dy, want, yt.SET_DY))
    if last_flip ~= nil and head.right ~= last_flip then flips = flips + 1 end
    last_flip = head.right
    local rel = rf.read("eg_cx") - yt.yoshi_xy()       -- the cursor from Yoshi: it sweeps a few px a frame
    if last_rel ~= nil and math.abs(rel - last_rel) > 24 then cursor_jumps = cursor_jumps + 1 end
    last_rel = rel
    if rf.read("spr_1602", ys) == 3 then turn_frames = turn_frames + 1 end
  end
  rf.assert(flips == 1 and turn_frames > 0, string.format("Yoshi's head flipped %d times in the turn (%d turn frames)", flips, turn_frames))
  rf.assert_eq(cursor_jumps, 1, "times the cursor jumped (changed side) in the turn")
  rf.pass()
end)
