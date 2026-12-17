# levels/ (Lunar Magic 3.71, step `levels`)

- `*.mwl`: imported with `Lunar Magic -ImportMultLevels <rom> levels\` (each file carries its level number).
- `all.map16`: imported with `-ImportAllMap16 <rom> all.map16` if present.

Only levels we made go here; vanilla levels are never committed (DESIGN.md "Levels: Level Lab"). Level Lab (YAML
levels decoded from `.mwl`) replaces hand-managed `.mwl` files when it lands.
