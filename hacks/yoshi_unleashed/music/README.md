# music/ (AddmusicK 1.0.11, step `addmusick`)

Overlaid onto the root of a scratch copy of AddmusicK (`build/tools/addmusick/`), then
`AddmusicK.exe -noblock <rom>` runs under Wine. Empty = the 40 vanilla songs are rebuilt from the tool's own
`music/originals/` (that is what the base game sounds like).

Same layout as the tool's folder: `Addmusic_list.txt`, `Addmusic_sound effects.txt` (top level, config),
`music/*.txt`, `samples/`, `1DF9/`, `1DFC/` (sound effects). Music only from sources with a CC0 / CC-BY licence
(DESIGN.md "Audio"); SFX are our own MML. Every file in a subfolder needs a row in `CREDITS.md`.
