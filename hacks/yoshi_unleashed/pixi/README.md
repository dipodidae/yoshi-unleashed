# pixi/ (PIXI 1.43, step `pixi`)

Overlaid onto a scratch copy of PIXI (`build/tools/pixi/`), then
`pixi.exe --script-mode -l list.txt <rom>` runs under Wine (extra options: hack.toml `[smw] pixi_flags`).

- `list.txt`: `<id> <cfg/json/asm file>` per line (PIXI `README.html`, "The List File"); empty = no custom sprites.
- `sprites/`, `shooters/`, `generators/`, `extended/`, `cluster/`, `routines/`: as in PIXI's own folder.

Every file in a subfolder needs a row in `CREDITS.md` (own work: Author `ours`).
