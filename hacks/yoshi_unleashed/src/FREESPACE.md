# ROM space ledger (SA-1 base, 4 MiB)

Our hand-written asar code (src/) lives only in the regions below. The community tools (Lunar Magic, PIXI, GPS,
UberASM, AddmusicK) own the rest of the ROM. `./rf check` fails when:
- an `org` in src/ is outside every row (addresses are SA-1 `sa1rom` SNES addresses);
- our asar step changes a byte outside every row;
- a `free` row is not empty in the SA-1 base, or not fully covered by RATS tags after our asar step;
- any tool step changes a byte inside any row.

Reserved banks and why: SMW-045..049 (packs/smw/notes/build.md). Vanilla hook sites (`hook` rows) need a citation
in the hook's header (src/hooks/README.md). The header checksum is rewritten by every build and needs no row.

| Start | End | Type | Owner file | Purpose |
|---|---|---|---|---|
| $B08000 | $B0FFFF | free | src/flutter/physics.asm | bank $B0: the flutter physics (FlutterPhysics, FlutterBounce); RATS tag from src/rats.asm |
| $B18000 | $B1FFFF | free | src/eggs/swallow.asm | bank $B1: eggs (EggSwallow, SpawnEgg); RATS tag from src/rats.asm |
| $B28000 | $B2FFFF | free | src/pound/pound.asm | bank $B2: the ground pound (PoundPhysics, PoundStomp, PoundDraw, PoundBounce); RATS tag from src/rats.asm |
| $B38000 | $B7FFFF | free | src/rats.asm | reserved banks $B3-$B7 (160 KiB): our code, RATS tag at each $xx8000 |
| $00D7E4 | $00D7E8 | hook | src/hooks/flutter_physics.asm | CODE_00D7E4 `LDY $1407 : BNE CODE_00D824` -> JML FlutterPhysics (SMWDisX bank_00.asm:10212-10214) |
| $01AA33 | $01AA36 | hook | src/hooks/flutter_bounce.asm | BoostMarioSpeed `LDA $74 : BNE Return01AA41` -> JML FlutterBounce (SMWDisX bank_01.asm:5694-5696) |
| $01F0D3 | $01F0D7 | hook | src/hooks/egg_swallow.asm | CODE_01F0D3 `LDA #$06 : STA $1DF9` (the gulp) -> JML EggSwallow (SMWDisX bank_01.asm:15159-15161) |
| $01F34F | $01F355 | hook | src/hooks/egg_mouth.asm | CODE_01F344 `LDA $1686,Y : AND #$02 : BEQ CODE_01F373` (stays in the mouth?) -> JML EggMouth (SMWDisX bank_01.asm:15482-15484) |
| $01F125 | $01F12C | hook | src/hooks/egg_berry.asm | CODE_01F125 `STA $18DA : LDY #$20 : STY $18DE` (the berry egg's lay) -> JML EggBerry (SMWDisX bank_01.asm:15198-15201) |
| $01A928 | $01A92B | hook | src/hooks/pound_stomp.asm | CODE_01A924 `LDA #$F8 : STA $7D` (the stomp kill's bounce) -> JML PoundStomp (SMWDisX bank_01.asm:5550-5551) |
| $00E458 | $00E45B | hook | src/hooks/pound_draw.asm | CODE_00E458 `JSR CODE_00F636 : PLB` (the end of DrawMarioAndYoshi) -> JML PoundDraw (SMWDisX bank_00.asm:11477-11478) |
| $00F823 | $00F827 | hook | src/hooks/pound_camera.asm | CODE_00F7F4 `LDX #$00 : STX ScreenScrollAtWill` (the camera's scroll-down path) -> JSL PoundCam : NOP (SMWDisX bank_00.asm:13808-13809) |
