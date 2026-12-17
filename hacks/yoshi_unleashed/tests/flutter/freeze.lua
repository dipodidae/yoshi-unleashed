-- The kick pose holds through a freeze (design/flutter.md "Kick animation"; an egg's hitstop, a message box): while
-- $9D holds the game the sprite loop still draws Yoshi and puts his own body back, so flutter.asm end: shows the
-- current kick pose again (not the next one); when the freeze lets go the cycle goes on from that pose; a flutter
-- that ends on a frozen frame shows no kick pose there (the kicks stop on the frame the flutter ends). The freeze
-- here is the egg hitstop's own: $9D and $13FB set before each frozen frame (uberasm/gamemode/eggs.asm main:).
-- @timeout 90
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local KICK = { [0x8540] = 0, [0x85C0] = 1, [0x8640] = 2 }   -- KickBody: the stand-in kick bodies (flutter.asm)

local function body() return rf.read("player_gfx_ptrs", 8) + 256 * rf.read("player_gfx_ptrs", 9) end

rf.test("flutter: the kick pose holds through a freeze", function()
  yt.enter()
  yt.settle()
  local n = 0
  rf.hold({ "b" }, 1)
  repeat rf.hold({ "b" }, 1); n = n + 1; rf.assert(n < 90, "no kick") until rf.read("fl_anim") ~= 0
  rf.hold({ "b" }, 4)
  local pose = rf.read("fl_kick_p")
  rf.assert(KICK[body()] == pose, string.format("body $%04X is not kick pose %d before the freeze", body(), pose))
  for f = 1, 6 do
    rf.write("sprite_lock", 1)
    rf.write("player_frozen", 1)
    rf.hold({ "b" }, 1)
    rf.assert_eq(rf.read("fl_kick_p"), pose, "the kick pose stepped on frozen frame " .. f)
    rf.assert(KICK[body()] == pose, string.format("frozen frame %d: body $%04X, want kick pose %d", f, body(), pose))
  end
  rf.write("sprite_lock", 0)
  rf.write("player_frozen", 0)
  local stepped = false
  for _ = 1, 4 do
    rf.hold({ "b" }, 1)
    if rf.read("fl_anim") ~= 0 then
      rf.assert(KICK[body()] ~= nil, string.format("body $%04X after the freeze is no kick pose", body()))
      if rf.read("fl_kick_p") ~= pose then stepped = true end
    end
  end
  rf.assert(stepped, "the kick cycle did not go on after the freeze")

  -- the flutter ends on a frozen frame: its kick pose is gone from then on. Kick pose 2's body ($8640) is also
  -- vanilla's falling body, so wait for pose 0 or 1 to tell them apart.
  n = 0
  repeat rf.hold({ "b" }, 1); n = n + 1; rf.assert(n < 120, "no kick pose 0 or 1")
  until rf.read("fl_anim") ~= 0 and rf.read("fl_kick_p") < 2
  local was = body()
  rf.assert(KICK[was] ~= nil and KICK[was] < 2, string.format("body $%04X before the end is not kick pose 0 or 1", was))
  for f = 1, 4 do
    rf.write("sprite_lock", 1)
    rf.write("player_frozen", 1)
    if f == 1 then rf.write("fl_st", 0) end        -- as if the physics had ended it on this frame
    rf.hold({}, 1)
    rf.assert(body() ~= was, string.format("frozen frame %d after the flutter ended: still the kick body $%04X", f, was))
    rf.assert_eq(rf.read("fl_anim"), 0, "the kick animation after the flutter ended")
  end
  rf.write("sprite_lock", 0)
  rf.write("player_frozen", 0)
  rf.pass()
end)
