; =============================================================================
; Yoshi Unleashed - our hand-written code (pack: smw, SA-1 base)
; `./rf build` assembles this onto a copy of the SA-1 base before PIXI/GPS/UberASM/AddmusicK run
; (hack.toml [smw] steps). Most game code belongs in uberasm/ (per level / game mode), pixi/ or gps/.
;
; Rules (AGENTS.md, SMW-045..049):
;  - Every `org` is a literal address inside a row of src/FREESPACE.md (./rf check enforces it).
;  - Our code lives in the reserved banks $B0-$B7, after each bank's RATS tag (src/rats.asm): code starts
;    at $xx8008. The tools must never write there (./rf check fails if one does).
;  - One file per hook under src/hooks/, with the header from src/hooks/README.md.
;  - No freecode / freedata / autoclean: the tools own the rest of the ROM.
;  - The ROM is SA-1: RAM $0100-$1FFF lives at $6100-$7FFF, direct page at $3000 (packs/smw/RAM.md).
; =============================================================================

sa1rom

incsrc "rats.asm"

incsrc "flutter/physics.asm"       ; the flutter (design/flutter.md) in bank $B0
incsrc "hooks/flutter_physics.asm" ; CODE_00D7E4 start -> FlutterPhysics
incsrc "hooks/flutter_bounce.asm"  ; BoostMarioSpeed start -> FlutterBounce (stomps arm the extended flutter)

incsrc "eggs/swallow.asm"          ; eggs (design/eggs.md): a swallow lays an egg, in bank $B1
incsrc "hooks/egg_swallow.asm"     ; CODE_01F0D3 (the gulp) start -> EggSwallow
incsrc "hooks/egg_mouth.asm"       ; CODE_01F344's stays-in-the-mouth test -> EggMouth (Koopas swallowed at once)
incsrc "hooks/egg_berry.asm"       ; CODE_01F125 (the berry egg's lay) -> EggBerry (the reward without an egg)

incsrc "pound/pound.asm"           ; the ground pound (design/pound.md) in bank $B2: FlutterPhysics calls PoundPhysics
incsrc "hooks/pound_stomp.asm"     ; CODE_01A924's bounce -> PoundStomp (the drop crushes without a bounce)
incsrc "hooks/pound_draw.asm"      ; the end of DrawMarioAndYoshi -> PoundDraw (the flip places the 4 blocks)
incsrc "hooks/pound_camera.asm"    ; CODE_00F7F4's scroll-down path -> PoundCam (the camera keeps up with the drop)
