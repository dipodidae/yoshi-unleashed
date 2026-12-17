-- packs/smw/lua/arcs.lua : measure Mario's jump arcs in one batched run (`./rf level arcs --measure`,
-- packs/smw/levellab/arcs.py). Room: packs/smw/levellab/rooms/arclab.yaml (a ledge top at row 12 ending at
-- RF_EDGE px, a floor 13 rows below), imported at RF_LEVEL.
-- For each powerup (small, big) and speed (walk = Right, run = Right+Y, pspeed = Right+Y with a full P-meter):
--   restore the level start, run right until 48 px before the edge, snapshot; then for each move
--   (jump = B, spin = A, fall = walk off) restore the snapshot, keep running, start the move at edge - 16 px and
--   hold every button until Mario lands on the floor. Every airborne frame is logged:
--   arcs.csv: case,t,x,y,vx,vy,in_air,p_meter   (t = 0: the first frame at edge - 16 with the move's buttons held;
--   arcs.py finds the takeoff = the last frame on the ground)
-- RAM names: packs/smw/RAM.md (player_x/y = next-frame position, speeds in 1/16 px per frame).
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. package.path
local rf = require("rf")

local LEVEL = tonumber(os.getenv("RF_LEVEL") or "1C0", 16)
local EDGE = tonumber(os.getenv("RF_EDGE") or "1024")
local rows = { "case,t,x,y,vx,vy,in_air,p_meter" }
local function s8(v) return v >= 128 and v - 256 or v end

local function log(case, t)
  rows[#rows + 1] = string.format("%s,%d,%d,%d,%d,%d,%d,%d", case, t, rf.read("player_x"), rf.read("player_y"),
    s8(rf.read("player_x_speed")), s8(rf.read("player_y_speed")), rf.read("player_in_air"), rf.read("p_meter"))
end

local SPEEDS = {
  walk = { "right" },
  run = { "right", "y" },
  pspeed = { "right", "y" },
}
local MOVES = { jump = "b", spin = "a" }      -- fall: no button, walk off the edge

rf.test("measure jump arcs in level " .. string.format("%03X", LEVEL), function()
  rf.smw.enter_level(LEVEL, { settle = 30 })
  local start = rf.snapshot()
  local info = { string.format("start_x %d", rf.read("player_x")), string.format("start_y %d", rf.read("player_y")),
                 string.format("edge %d", EDGE) }
  for _, powerup in ipairs({ 0, 1 }) do
    for _, speed in ipairs({ "walk", "run", "pspeed" }) do
      rf.restore(start)
      rf.write("powerup", powerup)
      local btn = SPEEDS[speed]
      local frames = 0
      -- run up: walk starts 200 px before the edge, run 110 px (top run speed, P-meter not yet full), pspeed from
      -- the level start (the P-meter fills on the way)
      local from = speed == "walk" and EDGE - 200 or (speed == "run" and EDGE - 110 or nil)
      if from then rf.write("player_x", from); rf.wait(1) end
      while rf.read("player_x") < EDGE - 48 do rf.hold(btn, 1); frames = frames + 1 end
      info[#info + 1] = string.format("runup_%d_%s frames %d vx %d p_meter %d", powerup, speed, frames,
        s8(rf.read("player_x_speed")), rf.read("p_meter"))
      local branch = rf.snapshot()
      for _, move in ipairs({ "jump", "spin", "fall" }) do
        rf.restore(branch)
        local case = string.format("%s_%s_%s", powerup == 0 and "small" or "big", speed, move)
        local hold = { table.unpack(btn) }
        while rf.read("player_x") < EDGE - 16 do rf.hold(btn, 1) end
        if MOVES[move] then hold[#hold + 1] = MOVES[move] end
        log(case, -1)                                    -- the last frame before the move: the origin
        local t, airborne = 0, false
        while t < 300 do                                 -- t = 0: first frame with the move's buttons held
          rf.hold(hold, 1)
          log(case, t)
          t = t + 1
          local air = rf.read("player_in_air") ~= 0
          if air then airborne = true end
          if airborne and not air then break end
        end
        info[#info + 1] = string.format("case %s frames %d", case, t)
      end
    end
  end
  local f = assert(io.open(rf.OUT .. "/arcs.csv", "w")); f:write(table.concat(rows, "\n") .. "\n"); f:close()
  f = assert(io.open(rf.OUT .. "/info.txt", "w")); f:write(table.concat(info, "\n") .. "\n"); f:close()
  rf.pass(#rows - 1 .. " frames logged")
end)
