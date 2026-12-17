# Credits

Every file in a subfolder of `pixi/`, `gps/`, `uberasm/` or `music/` needs a row here; `./rf check` fails
otherwise. Path is the file or a folder ending in `/`. Community resources: Source (URL) and Terms (as the
author states them) are required; download them only with the pinned tools (`./rf tools`) or by the human.
Our own work: Author `ours`, Source and Terms may be empty.

| Path | Resource | Author | Version | Source | Terms |
|---|---|---|---|---|---|
| uberasm/gamemode/flutter.asm | the flutter: level-start reset (M0-3), animation and sound (M0-4) | ours | | | |
| uberasm/gamemode/map_yoshi.asm | M0 switch: a green Yoshi and a cape on the map (M0-4, M0-4b); off for beta 1 (flags 0) | ours | | | |
| pixi/sprites/egg.asm | the egg: line, loose eggs (E-2) | ours | | | |
| pixi/sprites/egg.cfg | the egg's PIXI config (E-2) | ours | | | |
| uberasm/gamemode/eggs.asm | the egg manager: trail, line count (E-2) | ours | | | |
| uberasm/gamemode/eggs_reset.asm | eggs: a new game starts without carried eggs (E-4) | ours | | | |
| uberasm/level/egg_gfx.asm | eggs: our egg, shell and cursor tiles into every room (E-6) | ours | | | |
| music/1DF9/Egg aim tick.txt | eggs: aim tick SFX (E-7) | ours | | | |
| music/1DF9/Egg throw.txt | eggs: throw SFX (E-7) | ours | | | |
| music/1DF9/Egg ricochet 1.txt | eggs: ricochet SFX 1 (E-7) | ours | | | |
| music/1DF9/Egg ricochet 2.txt | eggs: ricochet SFX 2 (E-7) | ours | | | |
| music/1DF9/Egg ricochet 3.txt | eggs: ricochet SFX 3 (E-7) | ours | | | |
| music/1DFC/Egg up.txt | eggs: egg-up SFX (E-7) | ours | | | |
| music/1DFC/Egg break.txt | eggs: break SFX (E-7) | ours | | | |
| music/1DFC/Egg stars.txt | eggs: stars SFX (E-7) | ours | | | |
| music/1DFC/Egg down.txt | eggs: aim-cancel SFX (E-7) | ours | | | |
| music/1DF9/Flutter kick.txt | flutter: kick huff SFX (M0-7) | ours | | | |
| music/1DF9/Flutter extended.txt | flutter: extended-flutter whoop SFX (M0-7) | ours | | | |
| music/1DFC/Flutter perfect.txt | flutter: Perfect Flutter ding SFX (M0-7) | ours | | | |
| music/1DFC/Egg empty.txt | eggs: A with no egg SFX | ours | | | |
| music/1DF9/Egg laid.txt | eggs: an egg is laid SFX (E-13) | ours | | | |
| uberasm/gamemode/pound.asm | the ground pound: reset, the pad in a pound, the ways out (P-2) | ours | | | |
| music/1DF9/Pound flip.txt | the ground pound: flip whoosh SFX (P-2) | ours | | | |
| music/1DF9/Pound thud.txt | the ground pound: the impact's kapow on the 1DF9 port (P-9), a byte-for-byte copy of `1DFC/09 Bullet bill.txt` | Nintendo (vanilla SMW's sound data), as AddmusicK ships it | AddmusicK 1.0.11 | https://github.com/KungFuFurby/AddMusicKFF/releases/download/1.0.11/AddmusicK.1.0.11.zip | vanilla game data: private use only, never distributed (AGENTS.md "Legal": the repo is private) |
| uberasm/level/pound_gfx.asm | the ground pound: the flip's quarter-turned blocks in WRAM (P-5) | ours | | | |
