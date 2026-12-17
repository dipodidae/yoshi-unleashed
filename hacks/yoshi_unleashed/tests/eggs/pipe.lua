-- Eggs and pipes (design/eggs.md "The trail"): trail samples written while Mario is in a pipe animation ($71 = 5 or 6)
-- carry the pipe flag, and a line egg on one is drawn behind the foreground (OBJ priority 1, as Yoshi in the pipe).
-- In a pipe animation the trail samples every frame, and a room's first samples, written in its pipe exit, are air
-- samples, so the line follows Yoshi out of the pipe and ends at his feet with the level's priority, never jumping.
--   1. Out of a horizontal pipe (the Yellow Switch Palace's switch room 0CA): behind the pipe right after the exit,
--      the level's priority after a walk.
--   2. Up out of a floor pipe (Yoshi's Island 4's room 1BE): the eggs rise with Yoshi, behind the pipe, at most 8 px
--      a frame, and stand at his feet when he has stood still for a while.
--   3. Into a floor pipe (the state vanilla's pipe block sets, CODE_00F40A bank_00.asm:13232-13254, which freezes the
--      game): the line still moves after Yoshi, behind the pipe, and comes along into the next room.
-- @timeout 240
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local function priorities()
  local p = {}
  for _, t in ipairs(yt.oam_tiles(rf.read("eg_gfx_tile"), 1)) do p[#p + 1] = (t.attr >> 4) & 3 end
  return p
end

local function positions()
  local p = {}
  for _, e in ipairs(yt.eggs(yt.EGS.line)) do local x, y = yt.sprite_xy(e.slot); p[#p + 1] = { x = x, y = y } end
  return p
end

local function wait_anim(v, what)
  local n = 0
  while rf.read("player_anim") ~= v do rf.wait(1); n = n + 1; rf.assert(n < 150, what) end
end

rf.test("eggs: through pipes the line follows Yoshi behind the pipe", function()
  yt.enter()
  for k = 1, 2 do rf.assert(yt.feed(), "swallow " .. k) end
  rf.wait(2)

  rf.smw.warp(0x0CA, { settle = 0 })               -- 1. sideways out of a pipe
  wait_anim(5, "no pipe exit in 0CA")
  wait_anim(0, "the pipe exit in 0CA never ended")
  rf.wait(2)
  rf.assert_eq(rf.read("eg_count"), 2, "eggs in the line after the pipe")
  local p = priorities()
  rf.assert_eq(#p, 2, "eggs drawn after the pipe")
  for _, v in ipairs(p) do rf.assert_eq(v, 1, "an egg still in the pipe: OBJ priority") end
  local level = (rf.read("spr_props") >> 4) & 3
  rf.hold({ "right" }, 90)
  yt.settle()
  p = priorities()
  rf.assert_eq(#p, 2, "eggs drawn after the walk")
  for _, v in ipairs(p) do rf.assert_eq(v, level, "an egg out of the pipe: OBJ priority (the level's)") end

  rf.smw.warp(0x1BE, { settle = 0 })               -- 2. up out of a floor pipe
  wait_anim(6, "no pipe exit in 1BE")
  local last, rose, frames = nil, false, 0
  while rf.read("player_anim") == 6 do
    local now = positions()
    if #now == 2 and last and #last == 2 then
      for i = 1, 2 do
        rf.assert(math.abs(now[i].x - last[i].x) + math.abs(now[i].y - last[i].y) <= 8,
          string.format("egg %d jumped from %d,%d to %d,%d in the pipe exit", i, last[i].x, last[i].y, now[i].x, now[i].y))
        if now[i].y < last[i].y then rose = true end
      end
      for _, v in ipairs(priorities()) do rf.assert_eq(v, 1, "an egg in the pipe exit: OBJ priority") end
    end
    last = now
    rf.wait(1); frames = frames + 1; rf.assert(frames < 120, "the pipe exit in 1BE never ended")
  end
  rf.assert(rose, "the eggs did not rise with Yoshi out of the pipe")
  for _ = 1, 40 do
    local now = positions()
    for i = 1, #now do
      rf.assert(math.abs(now[i].x - last[i].x) + math.abs(now[i].y - last[i].y) <= 8, "egg " .. i .. " jumped after the exit")
    end
    last = now
    rf.wait(1)
  end
  local yx, yy = yt.yoshi_xy()
  for i, e in ipairs(positions()) do
    rf.assert(math.abs(e.x - yx) <= 2 and math.abs(e.y - (yy + 16)) <= 2,
      string.format("egg %d at %d,%d, not at Yoshi's feet (%d,%d) after the exit", i, e.x, e.y, yx, yy + 16))
  end
  level = (rf.read("spr_props") >> 4) & 3
  for _, v in ipairs(priorities()) do rf.assert_eq(v, level, "an egg out of the floor pipe: OBJ priority") end

  rf.hold({ "right" }, 40)                         -- 3. into a floor pipe: what vanilla's pipe block sets
  yt.settle()
  for i = 0, 31 do
    rf.write("exit_table_lo", 0xCA, i)
    rf.write("exit_table_hi", 0x04, i)
  end
  rf.write("sublevel_count", (rf.read("sublevel_count") + 1) & 0xFF)
  rf.write("pipe_timer", 0x30)
  rf.write("sprite_lock", 0x04)
  rf.write("player_dir", 0)
  rf.write("pipe_action", 3)
  rf.write("yoshi_in_pipe", 2)
  rf.write("player_anim", 6)
  local before = positions()
  local moved, behind = false, false
  for _ = 1, 40 do
    rf.wait(1)
    if rf.read("game_mode") ~= 0x14 then break end
    rf.assert(rf.read("sprite_lock") ~= 0, "the pipe entry does not freeze the game")
    local now = positions()
    for i = 1, math.min(#now, #before) do
      if now[i].x ~= before[i].x or now[i].y ~= before[i].y then moved = true end
    end
    for _, v in ipairs(priorities()) do if v == 1 then behind = true end end
  end
  rf.assert(moved, "the line stood still while Yoshi went into the pipe")
  rf.assert(behind, "no egg went behind the pipe")
  local n = 0
  while rf.read("game_mode") ~= 0x14 or rf.read("player_anim") ~= 0 do
    rf.wait(1); n = n + 1; rf.assert(n < 400, "no room after the pipe")
  end
  rf.wait(10)
  rf.assert_eq(rf.read("eg_count"), 2, "eggs in the line after going in by pipe")
  rf.pass()
end)
