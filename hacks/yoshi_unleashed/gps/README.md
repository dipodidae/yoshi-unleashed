# gps/ (GPS 1.4.4, step `gps`)

Overlaid onto a scratch copy of GPS (`build/tools/gps/`), then `gps.exe -l list.txt <rom>` runs under Wine
(extra options: hack.toml `[smw] gps_flags`).

- `list.txt`: `<block id>[:<acts like>] <file>` per line (`gps144/README.txt`, "The list format").
- `blocks/`, `routines/`: as in GPS's own folder.

Every file in a subfolder needs a row in `CREDITS.md` (own work: Author `ours`).
