-- The impact reads (design/pillars.md pillar 14, rules "Impact", "Drop"; design/pound.md "Landing", "Juice"): on the
-- impact frame vanilla's kapow ($1DFC $09) plays, the ground shakes 8 frames (screen_shake_timer), vanilla's contact
-- star (smoke sprite 2) flashes at his feet, two "Yoshi stomp" dust clouds (extended sprite $0F) slide out from his feet
-- with opposite X speeds ($18 / $E8), and Yoshi squats (his duck frame 4, YoshiDuckTimer) through the landing frames;
-- the game holds the next 3 frames (sprite_lock, the state stays 8, the dust stands still), then the landing goes on.
-- The drop leaves a star sparkle (minor extended sprite $05) every 2nd frame, at Yoshi's body, each left behind as he
-- falls.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local KAPOW, THUD, DUST, SPARKLE = 0x09, 0x38, 0x0F, 0x05

-- minor extended sprites spawned while listening: write callbacks on their numbers (BW-RAM $17F0-$17FB) from either
-- CPU, as yt.listen_puffs does for smoke; list of { t, slot }
local function listen_minext()
  local BW = emu.memType.snesSaveRam
  local rec = { list = {}, t = -1, refs = {} }
  for _, cpu in ipairs({ "snes", "sa1" }) do
    rec.refs[#rec.refs + 1] = { emu.addMemoryCallback(function(a, v)
      if v == SPARKLE then rec.list[#rec.list + 1] = { t = rec.t, slot = (a & 0x1FFF) - 0x17F0 } end
    end, emu.callbackType.write, 0x17F0, 0x17FB, emu.cpuType[cpu], BW), cpu }
  end
  function rec:stop()
    for _, r in ipairs(self.refs) do
      emu.removeMemoryCallback(r[1], emu.callbackType.write, 0x17F0, 0x17FB, emu.cpuType[r[2]], BW)
    end
  end
  return rec
end

rf.test("pound: the impact shakes, thuds, puffs dust and squats; the drop sparkles", function()
  yt.enter()
  rf.hold({ "right" }, 40)
  yt.still()
  local y0 = rf.read("player_y")
  yt.hop(12, 4)
  rf.assert_eq(yt.hold_until_pound({ "down" }, 30), 8, "no pound on the 8th frame of Down")
  rf.hold({}, 2)
  rf.write("player_y", y0 - 80)                    -- 80 px up: a drop of about 10 frames
  local n = 0
  repeat rf.hold({}, 1); n = n + 1; rf.assert(n < 40, "no drop")
  until rf.read("pd_state") == yt.PDS.hang and rf.read("pd_timer") == 0
  local snd, spk = yt.listen_sfx(), listen_minext()
  local drop, f, ys = 0, 0, {}
  while rf.read("pd_state") ~= yt.PDS.impact do
    f = f + 1
    snd.t, spk.t = f, f
    rf.hold({}, 1)
    ys[f] = rf.read("player_y")
    if rf.read("pd_state") == yt.PDS.hang then drop = drop + 1 end
    rf.assert(f < 60, "the drop never landed")
  end
  snd.t, spk.t = f + 1, f + 1
  rf.assert_eq(rf.read("screen_shake_timer"), 8, "ground shake frames on the impact frame")
  local star
  for i = 0, 3 do
    if rf.read("smoke_num", i) == 2 then star = i end
  end
  rf.assert(star, "no contact star on the impact frame")
  rf.assert_eq(rf.read("smoke_x", star), rf.read("player_x") & 0xFF, "the contact star's X (Mario's)")
  rf.assert_eq(rf.read("smoke_y", star), (rf.read("player_y") + 0x1E) & 0xFF, "the contact star's Y (Mario + $1E)")
  local dust = {}
  for i = 0, 9 do
    if rf.read("ext_spr_num", i) == DUST then dust[#dust + 1] = yt.s8(rf.read("ext_spr_x_speed", i)) end
  end
  table.sort(dust)
  rf.assert_eq(#dust, 2, "dust clouds on the impact frame")
  rf.assert(dust[1] == -24 and dust[2] == 24, string.format("dust clouds' X speeds %d, %d (-24, 24 expected)", dust[1], dust[2]))
  local dust_x = {}
  for i = 0, 9 do
    if rf.read("ext_spr_num", i) == DUST then dust_x[i] = rf.read("ext_spr_x_lo", i) end
  end
  local yslot = rf.read("yoshi_slot") - 1
  for k = 1, 3 + 5 do
    rf.hold({}, 1)
    rf.assert_eq(rf.read("spr_1602", yslot), 4, "Yoshi's frame " .. k .. " frames after the impact (his squat)")
    if k <= 3 then
      rf.assert(rf.read("sprite_lock") ~= 0, "the game does not hold " .. k .. " frames after the impact")
      rf.assert_eq(rf.read("pd_state"), yt.PDS.impact, "the landing went on in the hold (frame " .. k .. ")")
      for i, x in pairs(dust_x) do rf.assert_eq(rf.read("ext_spr_x_lo", i), x, "a dust cloud moved in the hold") end
    elseif k == 4 then
      rf.assert_eq(rf.read("pd_state"), 9, "the landing did not go on after the hold")
    end
  end
  rf.hold({}, 3)
  snd:stop()
  spk:stop()
  rf.assert_eq(snd:count(3, KAPOW, f - 1, f + 1), 1, "the kapow on the impact frame")
  rf.assert_eq(snd:count(0, THUD, f - 1, f + 9), 0, "the kapow went to $1DF9 with $1DFC free")
  local sparks = #spk.list
  rf.assert(sparks >= (drop - 1) // 2 and sparks <= (drop + 2) // 2,
    string.format("%d sparkles in a %d-frame drop (one every 2nd frame)", sparks, drop))
  for _, s in ipairs(spk.list) do
    rf.assert(s.t >= 1 and s.t <= f, "a sparkle outside the drop (frame " .. s.t .. ")")
  end
  rf.pass(string.format("kapow, shake 8, contact star, hold 3, dust -24/+24, squat; %d sparkles in %d drop frames", sparks, drop))
end)
