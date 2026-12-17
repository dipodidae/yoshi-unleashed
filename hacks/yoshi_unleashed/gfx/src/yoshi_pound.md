# Yoshi's ground pound frames (P-6)

Spec: `design/pound.md` "The drop pose and the squash" (when each frame shows, over which vanilla frame). Three
sprites, `yoshi_pound_<frame>`, each one 16x16 block in a PNG here, stored facing left as vanilla stores Yoshi;
palette `gfx/palettes/yoshi_pitch.toml` (green Yoshi's colours 1-7 by index). `./rf art import` turns them into
`gfx/sprites/yoshi_pound_<frame>.toml`, and `gfx/exgfx.toml` sheet `yoshipound` packs them for the WRAM copy.
Derived from his vanilla frames (AGENTS.md "Legal", `gfx/PROVENANCE.md`).

## The frames

| Sprite | Block | Started from (his sheet at `$7E8500`) | Drawn (stored facing left: x 0 is his front) | Shown |
|---|---|---|---|---|
| `yoshi_pound_look` | head | head `$00` | a heavy lid over the top of his eye: (8..10, 2) light green, an outline under it (8..11, 3); the pupil 2x2 at the eye's bottom front (8..9, 5..6), (8, 4) white. He looks down at the ground, set | the drop pose, with vanilla's rising body `$28` (`$7E8A00`) unchanged: its leg already points straight down |
| `yoshi_pound_shut` | head | head `$00` | the eye squeezed shut: its white and pupil become light green, crossed by a lid line of outline at (8..10, 4) and (10..11, 5) | the squash |
| `yoshi_pound_flat` | body | duck body `$22` | the shoe pressed flat: 2 rows tall instead of 3 (its top row (6..10, 8) becomes outline), spread across the block (red (5..12, 9) and (1..13, 10)), the sole's outline under all of it ((0..14, 11)) | the squash |

Every changed pixel is listed in `gfx/pound_frames.py` (`FRAMES`), the source of truth for the edits; the rest of
each block is vanilla's, so the head and body still join where Mario sits.

## The sheet (`build/gfx/yoshi_pound.bin`, 1 KiB, 16 tiles a row) and the WRAM copy

| Frame | Sheet tile | Top row (`!pd_art_top` = `$7E0C00`) | Bottom row (`!pd_art_bot` = `$7E0D00`) |
|---|---|---|---|
| `look` | `$00` | `$0C00` | `$0D00` |
| `shut` | `$02` | `$0C40` | `$0D40` |
| `flat` | `$04` | `$0C80` | `$0D80` |

`uberasm/level/pound_gfx.asm` copies the sheet's first 192 bytes of each row (tiles `$00-$05` and `$10-$15`) at every
room load; `uberasm/gamemode/pound.asm` `Pose` points Yoshi's head and body DynGfxTilePtr at them.

## How they were made, how to check them

1. `.venv/bin/python hacks/yoshi_unleashed/gfx/ref_yoshi.py`: his frames from the human's ROM into `build/ref/yoshi/`.
2. `.venv/bin/python hacks/yoshi_unleashed/gfx/pound_frames.py`: PhotoCraft (`photocraft-cli run`) paints each changed
   pixel with one single-point `paint.pencil` stroke on an RGBA copy of the vanilla block, in the palette's exact
   colours, then reads the PNG back and compares every pixel with the intended grid.
3. `./rf art import yoshi_unleashed`, `./rf art lint`, `./rf art sheet yoshi_unleashed yoshi_pound_look
   yoshi_pound_shut yoshi_pound_flat`, `./rf art gallery yoshi_unleashed`.
4. In the game: `PD_POWERUP=1 PD_DIR=right ./rf test yoshi_unleashed gfx/ref_pound.lua`, then
   `.venv/bin/python hacks/yoshi_unleashed/gfx/pound_review.py <name>`: `build/review/pound_<name>.png` and the GIFs.
   `tests/pound/frames.lua` checks the WRAM copy, the pointers on every frame and the uploaded pixels.
