-- tests/media/capture.lua : README media (GIF frames and stills) for the public mirror. NOT a test and in no suite of
-- hack.toml, so ./rf check never runs it; tests/media/capture.py drives it and builds the files.
--
-- One scenario per cold boot, named by env RF_MEDIA_SHOT (flutter | line | aim | ricochet | hero); RF_MEDIA_OUT = an
-- absolute folder: the scenario's pictures go to <RF_MEDIA_OUT>/<shot>/<game frame>.png and its notes to
-- <shot>/marks.txt ("<game frame> <name> <values>").
--
-- Pictures: emu.takeScreenshot() / emu.getScreenBuffer() in the test runner return a NEW picture only every 2nd game
-- frame (probe 2026-12-17: 40 calls, one per frame, give x=x=x=: the runner skips video frames), and a picture shows
-- the game about 2 frames before the call (notes/inbox/2026-12-17-frame-capture-lag.md). So `snap` keeps a picture only
-- when it differs from the last, and files are named by the game frame they were taken on; capture.py picks by name.
-- Build the mirror ROM first (the public build has !eg_pitcher = 0): see capture.py.
-- @timeout 300
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local SHOT = os.getenv("RF_MEDIA_SHOT") or "flutter"
local OUT = (os.getenv("RF_MEDIA_OUT") or rf.OUT) .. "/" .. SHOT
os.execute("mkdir -p '" .. OUT .. "'")
local marks = assert(io.open(OUT .. "/marks.txt", "w"))

local recording, prev = false, nil
local function snap()
  if not recording then return end
  local s = emu.takeScreenshot()
  if s == prev then return end
  prev = s
  local f = assert(io.open(string.format("%s/%05d.png", OUT, rf.frame()), "wb"))
  f:write(s); f:close()
end
local function mark(name, ...)
  marks:write(rf.frame(), " ", name, " ", table.concat({ ... }, " "), "\n"); marks:flush()
end
-- one game frame with `keys` held, then a picture (Y and X are Yoshi's tongue, never held here: he walks)
local cam_y = nil               -- set: the camera's Y is held there (the level's camera would follow a flutter up)
local quiet = false             -- set: every sprite but Yoshi is erased each frame
local function clear()          -- every sprite but Yoshi and the eggs
  local keep = rf.read("yoshi_slot") - 1
  for i = 0, 21 do
    if i ~= keep and not yt.is_egg(i) then rf.write("spr_status", 0, i) end
  end
end
local function step(keys, n)
  for _ = 1, n or 1 do
    if cam_y then rf.write("vert_scroll_setting", 0); rf.write("next_layer1_y", cam_y) end
    if quiet then clear() end
    rf.hold(keys or {}, 1); snap()
  end
end
local function xy() return rf.read("player_x"), rf.read("player_y") end

-- Yoshi's Island 1 (0x105, `./rf level render 105`): blue hills and grass; the start has the hill ahead (line, aim,
-- ricochet); the two small pits at level x 3405 and 3645 (flutter, hero) are reached by walking there.
local PITS = 3330

-- the eggs of the line, from Goombas Yoshi swallows (yt.feed), before the camera starts
local function eggs(n) for _ = 1, n do rf.assert(yt.feed(), "swallow") end end

-- walk right until Mario is at level x `x`; `quiet` erases every other sprite each frame (nothing hurts Yoshi on the
-- long walk) and hops with B when the walk is blocked
local function walk_to(x, keys, hush)
  quiet = hush or false
  local n, last, stuck = 0, -1, 0
  while rf.read("player_x") < x do
    local k = { table.unpack(keys or { "right" }) }
    local px = rf.read("player_x")
    stuck = (px == last) and stuck + 1 or 0
    last = px
    if quiet and stuck > 2 then k[#k + 1] = "b" end
    step(k); n = n + 1
    rf.assert(n < (hush and 4000 or 600), "never reached x " .. x)
  end
end
local function stop()
  local n = 0
  repeat step({}); n = n + 1; rf.assert(n < 120, "never stopped")
  until rf.read("player_x_speed") == 0 and rf.read("player_in_air") == 0
end

-- run right, jump at level x `jx`, hold B: the flutter (design/flutter.md). Returns the first kick frame.
local function flutter_jump(jx, max)
  walk_to(jx, { "right" }, quiet)
  cam_y = rf.read("layer1_y")
  local kick
  for _ = 1, max or 160 do
    step({ "right", "b" })
    if rf.read("fl_st") == 2 and not kick then kick = rf.frame(); mark("kick", xy()) end
    if kick and rf.read("player_in_air") == 0 then break end
  end
  return kick
end

local function throw_at(dx, dy)               -- aim, then throw along (dx, dy) (screen y down)
  yt.aim()
  mark("aim")
  local slot = yt.throw(yt.yi_angle(dx, dy))
  mark("throw")
  return slot
end

local SCENES = {}
local HX = tonumber(os.getenv("RF_MEDIA_HX") or "30")        -- hero: level x of the flutter jump (start area, before the hill)
local JX = tonumber(os.getenv("RF_MEDIA_JX") or "3375")      -- level x of the flutter jump

-- (1) mid-flutter over a pit, the line of eggs flowing down the arc behind Yoshi
function SCENES.flutter()
  walk_to(PITS, nil, true)
  stop()
  eggs(4)
  recording = true
  flutter_jump(JX, 160)
  step({}, 20)
end

-- (2) the line: walking right with 5 eggs
function SCENES.line()
  eggs(5)
  recording = true
  walk_to(240, { "right" })
  step({ "right" }, 20)
  mark("walked", xy())
end

-- (3) the aim cursor lined up on a Goomba ahead; the angle is held on the target every frame
function SCENES.aim()
  eggs(4)
  walk_to(150, { "right" }); stop()
  recording = true
  local yx, yy = yt.yoshi_xy()
  local t = yt.spawn(yt.GOOMBA, yx + 120, yy + 16)
  yt.aim(); mark("aim")
  for _ = 1, 40 do
    local sx, sy = yt.sprite_xy(t)
    local cx, cy = yt.release_centre()
    rf.write("eg_angle", yt.yi_angle(sx + 8 - cx, sy + 8 - cy))
    step({})
  end
end

-- (4) a ricochet: thrown down-right into the ground; the egg is red (what two ricochets make) and a Goomba stands just
-- past the bounce, so the shot has the bounce, the sparkle trail and the red egg's burst of 4 stars
function SCENES.ricochet()
  eggs(3)
  walk_to(150, { "right" }); stop()
  recording = true
  step({}, 10)
  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + 74, yy + 16)
  yt.aim(); mark("aim")
  local held = rf.read("eg_held") - 1
  rf.write("spr_1528", 2, held); rf.write("spr_1570", 2, held)       -- colour red, 2 ricochets so far
  yt.throw(yt.yi_angle(3, 2)); mark("throw")
  for _ = 1, 60 do step({}) end
end

-- (5) the GIF, in the start area: a flutter jump with the line of eggs, aim (the cursor sweeps, then settles on a Goomba),
-- a red egg's throw (bounce, sparkle trail, burst of stars), then a ground pound onto a Goomba
function SCENES.hero()
  eggs(4)
  recording = true
  step({}, 10)
  flutter_jump(HX, 200)
  cam_y = nil
  stop()
  step({}, 12)
  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + 74, yy + 16)
  yt.aim(); mark("aim")
  local held = rf.read("eg_held") - 1
  rf.write("spr_1528", 2, held); rf.write("spr_1570", 2, held)       -- red, as after 2 ricochets
  step({}, 14)                                                       -- the cursor sweeps
  local target = yt.yi_angle(3, 2)
  for _ = 1, 16 do                                                   -- then eases onto the target
    local a = rf.read("eg_angle")
    rf.write("eg_angle", a + math.max(-0x400, math.min(0x400, target - a)))
    step({})
  end
  yt.throw(target); mark("throw")
  for _ = 1, 40 do step({}) end
  -- the ground pound (design/pound.md): a hop, Down held in the air (the 8th frame starts it), a Goomba walks in under
  -- him during the freeze, the drop crushes it (no bounce), the impact shakes the screen and throws dust
  local gx, gy = yt.yoshi_xy()
  step({ "b" }, 6)
  local n = 0
  while rf.read("pd_state") == 0 do
    step({ "down" }); n = n + 1; rf.assert(n < 60, "no pound")
  end
  mark("pound")
  yt.spawn(yt.GOOMBA, gx + 10, gy + 16)
  step({ "down" }, 30)
  for _ = 1, 50 do step({}) end
end

rf.test("media: " .. SHOT, function()
  rf.assert(SCENES[SHOT], "unknown RF_MEDIA_SHOT " .. SHOT)
  yt.enter({ level = 0x105 })
  SCENES[SHOT]()
  marks:close()
  rf.pass()
end)
