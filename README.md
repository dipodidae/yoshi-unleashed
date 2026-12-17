<div align="center">

# 🥚 Yoshi Unleashed

**A Super Mario World ROM hack where Mario's Yoshi learns the moves from Yoshi's Island.**

Flutter jumps. Ground pounds. A trail of eggs. An aim cursor. Eggs that ricochet.

[![Download beta 1](https://img.shields.io/github/v/release/dipodidae/yoshi-unleashed?include_prereleases&label=download&color=3cb043)](https://github.com/dipodidae/yoshi-unleashed/releases)
![SNES](https://img.shields.io/badge/SNES-SA--1-7b5cd6)
![65816 assembly](https://img.shields.io/badge/65816-asar-555)
![Tests](https://img.shields.io/badge/headless%20tests-53-3cb043)
[![MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<img src="docs/media/hero.gif" alt="Mario on Yoshi flutters over a gap, throws an egg that bounces off a wall, then ground pounds" width="768">

</div>

<table>
  <tr>
    <td><img src="docs/media/flutter.png" alt="Yoshi flutters over a gap"></td>
    <td><img src="docs/media/egg_line.png" alt="A line of eggs follows Yoshi"></td>
  </tr>
  <tr>
    <td align="center"><b>Flutter</b>: hold B to hover across a gap</td>
    <td align="center"><b>Egg line</b>: up to six eggs follow Yoshi</td>
  </tr>
  <tr>
    <td><img src="docs/media/aim.png" alt="The aim cursor sweeps over an enemy"></td>
    <td><img src="docs/media/ricochet.png" alt="A thrown egg bounces off a wall with stars"></td>
  </tr>
  <tr>
    <td align="center"><b>Aim</b>: the cursor sweeps, press A to throw</td>
    <td align="center"><b>Ricochet</b>: eggs bounce three times before they break</td>
  </tr>
</table>

## Play it

1. Download `yoshi_unleashed.bps` from the [latest release](https://github.com/dipodidae/yoshi-unleashed/releases).
2. Apply it with [Flips](https://github.com/Sir-Walrus/Flips) to your own **Super Mario World (US 1.0), headerless**
   ROM. Check your copy first: its SHA-1 must be `6b47bb75d16514b6a476aa0c73a683a2a4c18765`.
3. Play the patched `.sfc` in any SA-1 capable emulator (Mesen, bsnes, snes9x 1.60+).

No ROM is included in this repository, and none will be.

## Controls on Yoshi

| Button | Does |
|---|---|
| **B** held in the air | flutter. Let go and press again at the top of the jump for a **Perfect Flutter** (one tile higher) |
| **Down** held in the air | **ground pound**: Yoshi stops dead, somersaults and drops straight down |
| **Y / X** | tongue. Every enemy Yoshi swallows lays an egg, Koopas and shells included. Up to 6 eggs follow him |
| **A** | the front egg goes up into Yoshi's hand and the cursor starts to sweep. **A** again throws it at the cursor |
| **Y**, or hold **Down** | put the egg back |
| **Down + A** | get off Yoshi (vanilla's A) |

Thrown eggs bounce off walls three times (green, then yellow, then red) and break on the fourth. They kill the
first enemy they hit: yellow pays a coin, red pays 2 bonus stars. They also hit ? blocks, pick up coins and catch
power-ups for Mario. Eggs stay with Yoshi through pipes, doors, the goal and into the next level.

Stomp an enemy while you flutter and you get a long **extended flutter**. Chaining flutters keeps you in the air,
but every flutter starts a little lower than the last, so you can't climb the sky on them. A caped Mario rides
along: when Yoshi's kicks run out, the cape catches the fall.

The **ground pound** is a commitment: once the drop starts there's no steering and no cancel. Yoshi falls at twice
his normal top speed and the ground shakes when he lands. Enemies under him are crushed without a bounce, so a stack
goes down in one drop. Spiky ones bounce him off. Turn blocks shatter and he keeps going, so one pound drills a whole
column. ? blocks and switches get hit from above.

## Beta 1: what's in, what's not

**In:**
- the flutter: hover, Perfect Flutter, extended flutter, cape catch;
- the ground pound: freeze, somersault, drop, crush, drill, camera that keeps up;
- eggs: swallow to lay, the line, aim, throw, ricochets, hits, carried between levels;
- Yoshi's own animations for the pitch and the pound, and sound effects for all of it.

**Not yet:**
- The levels are vanilla. Yoshi is wherever Super Mario World puts him: Yoshi's Island 2 is the first.

Found a bug? [Open an issue](https://github.com/dipodidae/yoshi-unleashed/issues) with the level and what you
pressed.

## Build it from source

Linux x86_64 (Debian/Ubuntu). The SMW community tools are Windows programs and run under Wine.

```sh
sudo apt-get install -y cmake xvfb python3-venv libsdl2-2.0-0 wine dotnet-sdk-10.0
make setup                                   # asar, flips, MesenCE and the pinned SMW tools into .tools/
./rf rom add smw ~/roms/smw.sfc              # verifies your ROM and links it; never copies it
./rf build yoshi_unleashed                   # -> hacks/yoshi_unleashed/build/yoshi_unleashed.sfc
./rf patch yoshi_unleashed                   # -> hacks/yoshi_unleashed/dist/yoshi_unleashed.bps
./rf check yoshi_unleashed                   # build + lint + ROM space ledger + every headless test
```

`make setup` downloads every tool from a pinned version with a pinned sha256 (`./rf tools smw` does the SMW tools
again if you installed Wine later). Nothing is installed system-wide.

## How it works

The hack is built on an **SA-1 base**, so the code has a second 65816 running at 10 MHz:

```
your ROM ─► Lunar Magic (expand to 4 MiB) ─► SA-1 Pack ─► our fixes      (cached base)
         ─► asar src/main.asm  ─► PIXI (the egg sprite) ─► GPS ─► UberASM ─► AddmusicK (SFX)
         ─► build/yoshi_unleashed.sfc ─► flips ─► dist/yoshi_unleashed.bps
```

| Where | What |
|---|---|
| [`src/hooks/`](hacks/yoshi_unleashed/src/hooks) | eight small hooks into vanilla code. Each one names its address, the instructions it replaces and where it jumps to |
| [`src/flutter/`](hacks/yoshi_unleashed/src/flutter) | the flutter physics, run in place of the start of Mario's vertical physics |
| [`src/pound/`](hacks/yoshi_unleashed/src/pound) | the ground pound: a 13-state machine (trigger, freeze, flip, drop, impact, squash), plus hooks for the crush, the somersault and the camera |
| [`src/eggs/`](hacks/yoshi_unleashed/src/eggs) | swallowing: every swallow lays an egg, and Koopas and shells are eaten at once |
| [`pixi/sprites/egg.asm`](hacks/yoshi_unleashed/pixi/sprites/egg.asm) | the egg: its state machine, the line, aiming, flight, ricochets, hits |
| [`uberasm/`](hacks/yoshi_unleashed/uberasm) | the egg manager (the A button, the trail of Yoshi's positions), egg graphics per level |
| [`music/`](hacks/yoshi_unleashed/music) | the sound effects, as AddmusicK text |
| [`src/FREESPACE.md`](hacks/yoshi_unleashed/src/FREESPACE.md) | the ROM space ledger: the build fails if code lands anywhere not listed there |

The flutter's numbers come from Yoshi's Island, converted to SMW's units: a brake toward a slow fall, then a gentle
lift, kept in 1/256 px per frame. The egg trail follows YI's own routine, which replays Yoshi's recent positions.

### Tests

[`hacks/yoshi_unleashed/tests/`](hacks/yoshi_unleashed/tests) holds 53 Lua tests that run headless in
[MesenCE](https://github.com/nesdev-org/MesenCE). Every test boots the ROM cold, with no savestates: it sets up its
own state, presses the buttons and checks RAM and the screen. Some of the checks:

- the flutter's peak height for each takeoff speed, within 2 px of a simulation;
- no button sequence can climb by chaining flutters;
- a pound drills a column of turn blocks and the camera keeps the impact on screen;
- an egg bounces three times and changes colour each time;
- six eggs thrown one after another never cost a lag frame.

```sh
./rf test yoshi_unleashed
```

## Made with Claude Code

Yoshi Unleashed is built by a human and a team of [Claude Code](https://claude.com/claude-code) agents in a private
workshop called *romforge*. One agent writes the 65816 assembly, one draws, one writes and runs the tests, and one
reviews against the design. The human plays every milestone and gives it a thumbs up or down. This repository is
the hack's public mirror, exported from that workshop with a single command.

## Credits and legal

- Super Mario World and Yoshi are trademarks of Nintendo. This is an unofficial fan project, not affiliated with
  or endorsed by Nintendo.
- This repository contains no ROM data; you need your own copy of the game. Yoshi's pitcher frames are fan edits
  of his original sprites (marked in [`gfx/PROVENANCE.md`](hacks/yoshi_unleashed/gfx/PROVENANCE.md)).
- Tools: [asar](https://github.com/RPGHacker/asar), [Flips](https://github.com/Sir-Walrus/Flips),
  [MesenCE](https://github.com/nesdev-org/MesenCE), Lunar Magic, SA-1 Pack, PIXI, GPS, UberASM Tool and AddmusicK,
  by the SMW Central community. They are downloaded at setup, not included.
- Our own code and sound effects: [MIT](LICENSE). Per-file credits: [`CREDITS.md`](hacks/yoshi_unleashed/CREDITS.md).
