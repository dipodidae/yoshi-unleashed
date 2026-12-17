-- Fruit never shows an egg (design/pillars.md pillar 6; design/eggs.md "Where eggs come from"): vanilla's berry
-- reward, a Yoshi egg laid in a 32-frame freeze after the 10th red berry (a mushroom inside) or the 2nd pink one (the
-- coin-game cloud), pops out of Yoshi's mouth at once instead: the reward sprite in normal status at his mouth (16 px
-- out from his sprite on the side he faces, level with it), a puff of smoke there and the spit sound, no freeze
-- (egg_laid_timer stays 0) and no Yoshi egg (sprite $2C) at all; a berry lays none of our eggs either. Facing right and
-- facing left. The berry is put in Yoshi's mouth the way his tongue does it on a berry tile (eaten_berry_type, then a
-- swallow reaches the gulp: SMWDisX bank_01.asm:15066-15072, :15163-15201).
-- @timeout 120
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local MUSHROOM, CLOUD, YOSHI_EGG = 0x74, 0x6A, 0x2C
local SFX_SPIT = 0x20
local MOUTH_DX = 16

local function find(num)
  for i = 0, 21 do
    if rf.read("spr_status", i) ~= 0 and rf.read("spr_num", i) == num and (rf.read("pixi_extra_bits", i) & 0x08) == 0 then
      return i
    end
  end
end

local function facing() return rf.read("spr_157c", rf.read("yoshi_slot") - 1) end   -- 0 right, 1 left

-- eat a berry of `kind` (1 red, 2 pink) with the count just below its reward; watch 60 frames
local function berry(kind, count_name, count, reward, what)
  local m0 = rf.read("eg_made")
  rf.write(count_name, count)
  rf.write("eaten_berry_type", kind)
  local snd = yt.listen_sfx()
  local puffs = yt.listen_puffs()
  local side = facing() == 0 and 1 or -1
  local yx, yy = yt.yoshi_xy()
  yt.spawn(yt.GOOMBA, yx + side * 28, yy + 16)    -- the gulp: a swallow while a berry is in his mouth
  rf.wait(2)
  rf.press({ "y" })
  local found, at, frozen, egg = nil, nil, false, false
  for f = 1, 60 do
    snd.t, puffs.t = f, f
    rf.wait(1)
    if not found then
      if rf.read("sprite_lock") ~= 0 then frozen = true end
      found = find(reward)
      if found then
        local x, y = yt.sprite_xy(found)
        local ox, oy = yt.yoshi_xy()
        at = { f = f, dx = x - ox, dy = y - oy, mx = (ox + side * MOUTH_DX) & 0xFF, my = oy & 0xFF,
               status = rf.read("spr_status", found) }
      end
    end
    if rf.read("egg_laid_timer") ~= 0 then frozen = true end
    if find(YOSHI_EGG) then egg = true end
  end
  snd:stop()
  puffs:stop()
  rf.assert(found, what .. ": no reward sprite came out")
  rf.assert_eq(at.status, 8, what .. ": the reward's status")
  rf.assert(math.abs(at.dx - side * MOUTH_DX) <= 2 and at.dy <= 0 and at.dy >= -4,
    string.format("%s: the reward came out at (%d, %d) from Yoshi, want his mouth (%d, 0)", what, at.dx, at.dy, side * MOUTH_DX))
  local puff
  for _, p in ipairs(puffs.list) do
    if p.t >= at.f - 1 and p.t <= at.f then puff = p end
  end
  rf.assert(puff, what .. ": no puff as the reward came out")
  local px, py = rf.read("smoke_x", puff.slot), rf.read("smoke_y", puff.slot)
  rf.assert(math.abs(((px - at.mx + 128) & 0xFF) - 128) <= 2 and math.abs(((py - at.my + 128) & 0xFF) - 128) <= 2,
    string.format("%s: the puff at level low bytes (%d, %d), want his mouth (%d, %d)", what, px, py, at.mx, at.my))
  rf.assert(not frozen, what .. ": the game froze for an egg lay")
  rf.assert(not egg, what .. ": a Yoshi egg (sprite $2C) appeared")
  rf.assert_eq(rf.read(count_name), 0, what .. ": the berry count after the reward")
  rf.assert_eq(rf.read("eg_made") - m0, 0, what .. ": our eggs laid by a berry")
  rf.assert(snd:count(0, SFX_SPIT, 1, 60) >= 1, what .. ": no spit sound")
end

rf.test("eggs: a berry's reward comes out of Yoshi's mouth, never in an egg", function()
  yt.enter()
  berry(1, "red_berries", 9, MUSHROOM, "the 10th red berry")
  yt.clear_sprites()
  rf.wait(10)
  berry(2, "pink_berries", 1, CLOUD, "the 2nd pink berry")
  yt.clear_sprites()
  rf.hold({ "right" }, 60)                          -- room on his left (he starts at the level's left edge)
  yt.settle()
  rf.hold({ "left" }, 2)                            -- turn round: the reward comes out on his left
  rf.wait(20)
  yt.settle()
  rf.assert_eq(facing(), 1, "Yoshi faces left")
  berry(1, "red_berries", 9, MUSHROOM, "the 10th red berry, facing left")
  rf.pass()
end)
