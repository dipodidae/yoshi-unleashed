# Yoshi's pitcher frames (E-14)

Spec: `design/eggs.md` "Hold and throw" (the frame list, when each frame shows, the egg's path). Five sprites,
`yoshi_pitch_<frame>`, each a 32x16 PNG here (head block x 0-15, body block x 16-31) stored facing left as vanilla
stores Yoshi; palette `gfx/palettes/yoshi_pitch.toml` (green Yoshi's colours 1-7 by index). `./rf art import` turns
them into `gfx/sprites/yoshi_pitch_<frame>.toml` (frames `head`, `body`), and `gfx/exgfx.toml` sheet `yoshipitch`
packs them for the WRAM copy. Derived from his vanilla frames (AGENTS.md "Legal", `gfx/PROVENANCE.md`).

## The frames

All coordinates face right, from Yoshi's sprite position. Every head is drawn for vanilla frame 0's layout: head
block at (+10, 0) (`YoshiHeadDispX` `$0A`, `$F6` facing left; `YoshiHeadDispY` 0; `YoshiPositionY` 0,
SMWDisX bank_01.asm:14818-14836), body block at (0, +16). Over his walking frames 1 and 2 vanilla's own offsets
apply ((9, 0) and (10, 1), 1 px lower) and the heads still read (review row 3). The arm is the far one: it stays
behind his head, so only the hand shows, in the 4 free rows on top of the head; Mario covers everything behind it.

| Frame | Started from (vanilla tiles of his sheet at `$7E8500`) | Drawn | The hand (head block) |
|---|---|---|---|
| `reach` | head `$00` + body `$0A` | an open hand raised over the back of his snout | open, (19..25, 0..4) |
| `set` | head `$0C` (his rising head: tilted back, the weight back) + body `$0A` | a fist on the egg's right side, the egg tucked behind his head | fist, (18..23, 0..3) |
| `swing` | head `$00` + body `$0A` | the fist on top of his head under the egg: over the top | fist, (18..23, 0..4) |
| `release` | head `$00` + body `$0A` | the fist on a raised wrist over the front of his snout, at the egg's lower left; mouth open (tongue `r`/`o`) | fist, (20..25, 0..3), wrist (22..23, 3) |
| `follow` | head `$00` + body `$06` | mouth open; no hand (it went with the egg) | none |

Bodies are vanilla's walking bodies (`$0A`: the stride; `$06`: the back foot coming through for the follow-through)
with the legs 1 px lower, so the feet stand on the ground at `YoshiPositionY` 0. Rows 0-3 (the saddle) are
vanilla's: Mario's seat does not move.

## The egg (vanilla's 16x16; its picture fills x 1-14, centre (7.5, 7.5) of its box; drawn behind head and Mario)

| Shown | The egg's top-left | Its centre (the hand point) | Against the eggs.md table |
|---|---|---|---|
| `reach` (WINDUP) | rising from the line to S, half the way each frame | | as the table |
| `set` | S = (8, -11) | (15.5, -3.5) | was (0, -16): there it sat on Mario's cap |
| `swing` | (10, -13), then (12, -15) | (17.5, -5.5), (19.5, -7.5) | was (-2, -17), then (10, -21): the hand cannot rise above y 0 (the head block's top), so the egg stays on it; the first frame 2 px short for motion (wired in E-14 part 2) |
| `release` | (20, -14) | (27.5, -6.5) | the table's |
| `follow` (the launch) | R = (28, -6), then flying | (35.5, 1.5) | the table's |

Facing left the OAM mirrors the whole picture about his sprite X + 8 (gfx/ref_rider.lua, 2026-12-17: head at X-10
against X+10, body at X, Mario's blocks at X+2 against X-2): a point x becomes 16 - x, and the egg's box x becomes -x
(its picture is symmetric). The pitcher path uses -x, by Yoshi's own facing (`pixi/sprites/egg.asm` EggAt); 4 - x stays
for the snout-tip hold with `!eg_pitcher` = 0.

## The sheet (`build/gfx/yoshi_pitch.bin`, 2 KiB, 16 tiles a row)

| Frame | Head tile | Body tile | Head source (from `!eg_pitch_buf`) | Body source |
|---|---|---|---|---|
| `reach` | `$00` | `$02` | +$000, +$200 | +$040, +$240 |
| `set` | `$04` | `$06` | +$080, +$280 | +$0C0, +$2C0 |
| `swing` | `$08` | `$0A` | +$100, +$300 | +$140, +$340 |
| `release` | `$0C` | `$0E` | +$180, +$380 | +$1C0, +$3C0 |
| `follow` | `$20` | `$22` | +$400, +$600 | +$440, +$640 |

A block's top row, then its bottom row (+$200, as in vanilla's sheet): `pitch_src` in `uberasm/gamemode/eggs.asm`.

## How they were made, how to check them

1. `.venv/bin/python hacks/yoshi_unleashed/gfx/ref_yoshi.py`: his frames from the human's ROM into `build/ref/yoshi/`
   (GFX33 unpacked and widened as GM01 does; equal byte for byte to WRAM `$7E8500-$7E90FF` in a level).
2. PhotoCraft (`photocraft-cli run`): `paint.pencil` per run of changed pixels on 32x16 RGBA copies of the vanilla
   blocks, stored orientation; exported RGBA in the palette's exact colours (the drawings start from extracted RGB art).
3. `./rf test yoshi_unleashed gfx/ref_rider.lua` (caped Mario on Yoshi: OAM, VRAM, CGRAM), then `ref_yoshi.py review`:
   `build/review/yoshi_pitch_review.png` (standing with Mario, alone, the head over his walking legs; 1x),
   `yoshi_pitch_throw.gif` (60 fps, the egg at the points above), `yoshi_pitch_throw_slow.gif`, `yoshi_pitch_strip.png`.
4. Art lint compares a sprite's consecutive frames, here head and body: `follow` is at 34% drift (limit 35%).
