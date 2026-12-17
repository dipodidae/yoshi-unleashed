# Pack: smw

Super Mario World, US 1.0, headerless (512 KiB, CRC32 `B19ED489`, LoROM). Hacks build on an **SA-1 base**
made with the SMW community toolchain, driven entirely by `./rf` on Linux (Wine for the Windows tools).
Why it is shaped this way: `DESIGN.md` "SMW pack".

**Status (2026-12-11): the build pipeline and Level Lab v1 work.** `./rf new <name> --pack smw` scaffolds a
hack that builds (SA-1, 4 MiB), boots to the title screen in a cold-boot test and patches (`dist/<name>.bps`) with
`./rf check`. Levels round-trip `.mwl` <-> YAML byte-exactly and render to a full-level PNG from the emulator
(`./rf level render`, `LEVELLAB.md`); Lua tests start in any level with `rf.smw.enter_level(n)`. Level Lab v1 adds
edit ops and empty original levels (`./rf level op/new`), pattern stamps (`./rf level stamp`), Mario's measured jump
arcs (`levellab/arcs.json`) and a reachability check with Screw charges (`./rf level reach`, `--overlay reach`).
Next: the leak check, full byte attribution, Level Lab v2 (`TODO.md`).

## Start

1. `./rf rom add smw <your ROM>`: verifies and links `roms/smw.sfc`.
2. `./rf vendor smw`: clones SMWDisX and snesrev/smw (read-only references) into `vendor/smw/`.
3. `sudo apt-get install -y wine dotnet-sdk-10.0`, then `make setup` (it runs `./rf tools smw` when both exist).
4. `./rf new <name> --pack smw`, then `./rf check <name>`.

## Pipeline

```
base (cached in packs/smw/build/base/<key>/, rebuilt when a tool pin changes):
  roms/smw.sfc -> Lunar Magic -ExpandROM 4MB -> asar SA-1 Pack sa1.asm -> asar base/sa1_fixes.asm
  -> LM export + import level 105
hack (hacks/<name>/build/, steps from hack.toml [smw] steps):
  copy of base -> asar src/main.asm (-werror; ledger snapshot) -> exgfx gfx/exgfx.toml sheets
  into build/gfx/ (tools see it as ../gfx/) -> LM levels/*.mwl + all.map16 -> PIXI pixi/
  -> GPS gps/ -> UberASM uberasm/ -> AddmusicK music/ -> header checksum -> strip LM's header
  -> build/<name>.sfc (4 MiB, headerless) -> ./rf patch -> dist/<name>.bps (against roms/smw.sfc)
```

Each tool runs in a scratch copy of its folder (`build/tools/<tool>/`) with the hack's folder overlaid, so
`.tools/` stays pristine; logs land in `build/logs/<step>.log`; any tool error fails the build.

## Commands

| Command | Does |
|---|---|
| `./rf tools smw` | download the pinned archives (sha256-checked) into `.tools/smw/dl/`, unzip, build `libasar.so` + UberASMTool (.NET); idempotent |
| `./rf new <name> --pack smw` | scaffold from `core/template/hack` + `packs/smw/template`, then build, test and check |
| `./rf build <name>` | base (cached) + hack stage; ledger checks |
| `./rf check <name>` | build + credits + ledger + Lua tests (`tests/smoke/boot.lua`: cold boot to the title screen; `enter_level.lua`: cold boot into level 105) |
| `./rf level render 105 --hack <name> --overlay collision,sprites,entrances` | full-level PNG from the emulator (`LEVELLAB.md` "Render") |
| `./rf level new l.yaml --screens 8 --tileset 7`, `op`, `stamp` | make and edit an original level (`LEVELLAB.md` "Edit ops", "Stamps") |
| `./rf level reach l.yaml --hack <name> --charges` | goal reachable from the entrance? route, tight jumps, charge budgets (`LEVELLAB.md` "Reachability") |
| `./rf patch <name>` | build, then `dist/<name>.bps` |

## Hack layout (from `template/`)

| Path | What |
|---|---|
| `hack.toml` `[smw]` | `steps`, `pixi_flags`, `gps_flags` |
| `src/main.asm`, `src/rats.asm`, `src/FREESPACE.md` | our asar code in the reserved banks `$B0-$B7` (SMW-045) |
| `uberasm/`, `pixi/`, `gps/`, `music/` | each mirrors its tool's folder (`list.txt` + subfolders) |
| `shared/` | `*.asm` defines copied into every tool's scratch folder as `shared/` (include `"../shared/x.asm"` from a tool subfolder) |
| `levels/` | Level Lab `*.yaml`, `*.mwl`, `map16.toml` (our Map16 tiles, patched into LM's all-Map16 export at build time) for Lunar Magic |
| `CREDITS.md` | a row per file in a tool subfolder: community resources (URL, author, version, terms) or `ours` |

## Files

| File | What it holds |
|---|---|
| `pack.toml` | ROM identity, `[build]` (pipeline, SA-1 mapper, size, checksum), pinned references (`[[vendor]]`), tools (`[[tool]]`: archive, dir, exe, sha256) and native builds (`[native.*]`) |
| `notes/INDEX.md` | lessons with stable IDs (`SMW-nnn`), one file per topic: toolchain, build, levels, engine, gfx, audio |
| `TODO.md` | open pack work |
| `RAM.md` | cited RAM map: SA-1 address (column 2, read by tests) + vanilla address per row, free RAM, handoff corrections |
| `SITES.md` | main loop / budget-probe sites, game modes, callable routines, hijacks the tools occupy, free ROM after LM + SA-1 |
| `template/` | files every new SMW hack starts with |
| `LEVELLAB.md`, `levellab/` | Level Lab: lossless `.mwl` <-> YAML codec, LM export/import, vanilla guard, emulator render (v0); edit ops, stamps (`levellab/stamps/`), measured arcs (`arcs.json`, `rooms/`), reachability (v1) (`./rf level`) |
| `lua/` | Lua for MesenCE: `smw.lua` (`rf.smw.enter_level` and friends, for every hack's tests), `render.lua` (the render script), `arcs.lua` (the arc measurement) |
