-- A swallow lays an egg, at once (design/pillars.md pillar 6; design/eggs.md "Where eggs come from"): tonguing a
-- Goomba lays one green egg that joins the line and keeps the vanilla coin for the swallow; it pops out of Yoshi's
-- back: a smoke puff, the egg drawn up to 8 px higher over its first 16 frames, and "Egg laid" ($1DF9 $36) 9 frames
-- after the gulp. A green Koopa, a red Koopa and a Parakoopa are swallowed the moment the tongue brings them back
-- (nothing stays in Yoshi's mouth) and lay one each; a mushroom (the power-up path) lays none, and a key still stays
-- in his mouth (vanilla) and lays none when it is swallowed.
-- @timeout 150
package.path = os.getenv("RF_LUA") .. "/?.lua;" .. os.getenv("RF_HACK_DIR") .. "/tests/lib/?.lua;" .. package.path
local rf = require("rf")
local yt = require("yoshitest")

local KOOPA_GREEN, KOOPA_RED, PARAKOOPA = 0x04, 0x05, 0x08
local KEY = 0x80
local SFX_LAID, SFX_GULP = 0x36, 0x06

-- tongue a sprite that stays in the mouth, then let the mouth timer run out now (it swallows at 0, every 4 frames:
-- SMWDisX bank_01.asm:15263-15278)
local function feed_held(num)
  local yx, yy = yt.yoshi_xy()
  yt.spawn(num, yx + 28, yy + 16)
  rf.wait(2)
  rf.press({ "y" })
  for _ = 1, 90 do
    rf.wait(1)
    if rf.read("yoshi_swallow_timer") ~= 0 then
      rf.write("yoshi_swallow_timer", 1)
      rf.wait(40)
      return true
    end
  end
  return false
end

-- tongue a Koopa: it must be gone (eaten) with an egg more, and never sit in Yoshi's mouth
local function koopa(num, what)
  local m0 = rf.read("eg_made")
  local yx, yy = yt.yoshi_xy()
  local i = yt.spawn(num, yx + 28, yy + 16)
  rf.wait(2)
  rf.press({ "y" })
  local held = false
  for _ = 1, 40 do
    rf.wait(1)
    if rf.read("yoshi_swallow_timer") ~= 0 then held = true end
  end
  rf.assert(not held, what .. " sat in Yoshi's mouth")
  rf.assert(rf.read("spr_status", i) == 0 or yt.is_egg(i), what .. " was not eaten")
  rf.assert_eq(rf.read("eg_made") - m0, 1, "eggs laid by " .. what)
end

rf.test("eggs: every enemy is an egg at once, Koopas too; it pops out of Yoshi; items lay none", function()
  yt.enter()
  local c0, m0 = rf.read("coins"), rf.read("eg_made")
  local snd = yt.listen_sfx()
  local puffs = yt.listen_puffs()
  local yx, yy = yt.yoshi_xy()
  local g = yt.spawn(yt.GOOMBA, yx + 28, yy + 16)
  rf.wait(2)
  rf.press({ "y" })
  local t, gulp, lift = 0, nil, 0
  for f = 1, 80 do
    snd.t, puffs.t = f, f
    rf.wait(1)
    local e = yt.eggs()
    if #e == 1 then
      local ex, ey = yt.sprite_xy(e[1].slot)
      local sy = ey - rf.read("layer1_y")
      for _, o in ipairs(yt.oam_tiles(0x00, 1)) do
        if math.abs(o.x - ((ex - rf.read("layer1_x")) & 0xFF)) <= 1 then lift = math.max(lift, sy - o.y) end
      end
    end
  end
  snd:stop()
  puffs:stop()
  rf.assert(rf.read("spr_status", g) == 0 or yt.is_egg(g), "the Goomba was not eaten")   -- its slot may hold the egg
  rf.assert_eq(rf.read("eg_made") - m0, 1, "eggs laid by one Goomba")
  rf.assert_eq(rf.read("eg_count"), 1, "eggs in the line")
  local e = yt.eggs()
  rf.assert_eq(#e, 1, "egg sprites")
  rf.assert_eq(e[1].st, yt.EGS.line, "the egg's state")
  rf.assert_eq(e[1].colour, 0, "a new egg's colour (green)")
  rf.assert_eq(rf.read("coins") - c0, 1, "coins for the swallow (vanilla)")
  rf.assert(lift >= 7 and lift <= 8, string.format("the laid egg hopped %d px (want 8)", lift))
  rf.assert(#puffs.list >= 1, "no puff where the egg came out")
  local tg, tl
  for _, s in ipairs(snd.list) do
    if s.port == 0 and s.v == SFX_GULP and not tg then tg = s.t end
    if s.port == 0 and s.v == SFX_LAID then rf.assert(not tl, "Egg laid sent twice"); tl = s.t end
  end
  rf.assert(tg and tl, "the gulp or Egg laid was never sent")
  rf.assert_eq(tl - tg, 9, "frames from the gulp to Egg laid (after the gulp's first note, design/eggs.md \"The lay\")")

  koopa(KOOPA_GREEN, "a green Koopa")
  koopa(KOOPA_RED, "a red Koopa")
  koopa(PARAKOOPA, "a Parakoopa")
  rf.assert_eq(rf.read("eg_count"), 4, "eggs in the line after the Koopas")

  local m1 = rf.read("eg_made")
  rf.assert(yt.feed(yt.MUSHROOM), "Yoshi did not eat the mushroom")
  yt.settle()                               -- the grow animation freezes the game
  rf.assert(feed_held(KEY), "the key never reached Yoshi's mouth")
  rf.assert_eq(rf.read("eg_made") - m1, 0, "eggs laid by a mushroom and a key")
  rf.assert_eq(#yt.eggs(), 4, "egg sprites")
  rf.pass()
end)
