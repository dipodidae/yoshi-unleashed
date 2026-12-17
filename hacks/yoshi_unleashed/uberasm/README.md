# uberasm/ (UberASM Tool 2.1, step `uberasm`)

Overlaid onto a scratch copy of the tool (`build/tools/uberasm/`), then `UberASMTool list.txt <rom>` runs
natively. Same layout as the tool's own folder:

- `list.txt`: which file runs in which level / overworld / game mode (tool `readme.html`, "The List File").
- `level/`, `gamemode/`, `overworld/`, `library/`: code files (labels `init:`, `main:`, `end:`, `load:`, `nmi:`).
  Add `;>sa1 main` to run `main:` on the SA-1 CPU (readme "SA-1").

Every file in a subfolder needs a row in `CREDITS.md` (own work: Author `ours`).
