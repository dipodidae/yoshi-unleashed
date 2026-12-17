-- packs/smw/lua/arcs_extra.lua : measure a hack's extra mid-air move on the hack's ROM
-- (`./rf level arcs --measure --hack H`, packs/smw/levellab/arcs.py measure_extra). Same room as arcs.lua
-- (rooms/arclab.yaml: a ledge top at row 12 ending at RF_EDGE px, a floor 13 rows below), imported at RF_LEVEL.
-- Env: RF_MOVE (name), RF_MOVE_BUTTON (the button that fires it, e.g. r), RF_MOVE_SET ("ram_name=value,...":
-- RAM written right before the button, e.g. screw_charges=3; names from the pack/hack RAM.md), RF_MOVE_ACTIVE
-- (RAM name that is non-zero while the move runs, optional).
-- Cases, for each speed (walk = Right, run = Right+Y from 110 px before the edge, big Mario: small = big,
-- arcs.json): jump with B held, fire the move at the jump's peak (first frame with Y speed >= 0); then either keep
-- B held ("held") or let go of B the frame after firing ("released"); plus walk off the edge and fire 8 frames
-- later ("fall", B held after firing). The frame before firing (t = -1, the origin) and every frame from the fire frame (t = 0) to landing are logged:
--   extra.csv: case,t,x,y,vx,vy,in_air,active,blocked,cam_y
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local LEVEL = tonumber(os.getenv("RF_LEVEL") or "1C0", 16)
local EDGE = tonumber(os.getenv("RF_EDGE") or "1024")
local MOVE = os.getenv("RF_MOVE") or "extra"
local BUTTON = os.getenv("RF_MOVE_BUTTON") or "r"
local ACTIVE = os.getenv("RF_MOVE_ACTIVE") or ""
local SET = {}
for k, v in string.gmatch(os.getenv("RF_MOVE_SET") or "", "([%w_]+)=(%d+)") do SET[#SET + 1] = { k, tonumber(v) } end

local rows = { "case,t,x,y,vx,vy,in_air,active,blocked,cam_y" }
local function s8(v) return v >= 128 and v - 256 or v end
local function s16(v) return v >= 32768 and v - 65536 or v end   -- above the level top player_y is negative
local function log(case, t)
  rows[#rows + 1] = string.format("%s,%d,%d,%d,%d,%d,%d,%d,%d,%d", case, t, rf.read("player_x"), s16(rf.read("player_y")),
    s8(rf.read("player_x_speed")), s8(rf.read("player_y_speed")), rf.read("player_in_air"),
    ACTIVE ~= "" and rf.read(ACTIVE) or 0, rf.read("player_blocked"), rf.read("layer1_y"))
end

local SPEEDS = { walk = { "right" }, run = { "right", "y" } }

local function fly(case, btn, after)
  -- fire: set the RAM, press the button for one frame (t = 0), then hold `after` until landing
  log(case, -1)                                  -- the origin: where Mario is before the fire frame
  for _, kv in ipairs(SET) do rf.write(kv[1], kv[2]) end
  local fire = { table.unpack(btn) }
  fire[#fire + 1] = "b"
  fire[#fire + 1] = BUTTON
  rf.hold(fire, 1)
  log(case, 0)
  local t = 1
  while t < 300 do
    rf.hold(after, 1)
    log(case, t)
    t = t + 1
    if rf.read("player_in_air") == 0 then break end
  end
  return t
end

rf.test("measure extra move " .. MOVE .. " in level " .. string.format("%03X", LEVEL), function()
  rf.smw.enter_level(LEVEL, { settle = 30 })
  -- the room has no vertical scroll (header 0): the player code keeps Mario at most $80 px above the camera
  -- (CODE_00F595, SMWDisX bank_00.asm:13470-13476), which cuts a launch from a jump's peak short. Scroll at
  -- will (1, bank_05.asm:636-645 -> CODE_00F7F4) lets the camera follow him up.
  rf.write("vert_scroll_setting", 1)
  local start = rf.snapshot()
  local info = { "move " .. MOVE, "button " .. BUTTON, string.format("edge %d", EDGE) }
  for _, speed in ipairs({ "walk", "run" }) do
    rf.restore(start)
    rf.write("powerup", 1)
    local btn = SPEEDS[speed]
    rf.write("player_x", speed == "walk" and EDGE - 200 or EDGE - 110)
    rf.wait(1)
    while rf.read("player_x") < EDGE - 16 do rf.hold(btn, 1) end
    local branch = rf.snapshot()
    for _, how in ipairs({ "held", "released", "fall" }) do
      rf.restore(branch)
      local case = string.format("%s_%s", speed, how)
      if how == "fall" then
        local n = 0
        while rf.read("player_in_air") == 0 do rf.hold(btn, 1); n = n + 1; rf.assert(n < 120, "never walked off") end
        rf.hold(btn, 7)
      else
        local jb = { table.unpack(btn) }
        jb[#jb + 1] = "b"
        rf.hold(jb, 1)
        local n = 0
        while s8(rf.read("player_y_speed")) < 0 do rf.hold(jb, 1); n = n + 1; rf.assert(n < 120, "no peak") end
      end
      local after = { table.unpack(btn) }
      if how ~= "released" then after[#after + 1] = "b" end
      local t = fly(case, btn, after)
      info[#info + 1] = string.format("case %s frames %d", case, t)
    end
  end
  local f = assert(io.open(rf.OUT .. "/extra.csv", "w")); f:write(table.concat(rows, "\n") .. "\n"); f:close()
  f = assert(io.open(rf.OUT .. "/extra_info.txt", "w")); f:write(table.concat(info, "\n") .. "\n"); f:close()
  rf.pass(#rows - 1 .. " frames logged")
end)
