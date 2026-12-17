"""`./rf art player <hack>`: the player's graphics (SMW pack) from sprite DSL frames, in vanilla's tile slots.

How SMW draws the player (SMW-093..091, packs/smw/notes/gfx.md):
  - GFX32 is decompressed once at boot into WRAM `MarioGraphics` = $7E2000-$7E7CFF (744 4bpp tiles, a 16-tile-wide
    sheet; SMWDisX bank_00.asm:6250-6293 CODE_00B888, called from GM01 at :2300; rammap.asm:2092).
  - Every frame DrawMarioAndYoshi picks two 16x16 blocks per pose from DATA_00E00C (top) / DATA_00E0CC (bottom),
    indexed by pose + TilesetIndex[$19] ($00/$46/$83/$46: small/big/cape/fire; poses >= $3D are shared)
    (bank_00.asm:11108-11109, :11145-11196, :11398-11410). A block byte T addresses sheet tile
    2*(T&7) + 32*(T>>4) + (T&8 ? 512 : 0) (CODE_00F636, :13558-13608), and MarioGFXDMA copies the blocks to OBJ
    tiles $00-$09/$10-$19 and one 8x8 to $7F (:4551-4610).
  - The cape is a 16x16 block at sheet tile $0C (any tile) and an 8x8 sheet tile $0D, from DATA_00E1D4-E1D8 and
    DATA_00E23A (:11198-11251, :11427-11476). Some poses add static 8x8 tiles from sprite slot SP1 (GFX00) via
    TileExpansion_/Mario8x8Tiles (:11111-11142); the fireball is SP1 tiles $2C/$2D (bank_02.asm:4272, :4379).
  - Palettes: PlayerColors ($00B2C8, 4 x 10 colours = CGRAM $86-$8F) via the pointer table DATA_00E2A2
    (:6163-6167, :11257-11265, :11324-11332); small, big and cape share one row, fire has its own.

The tables are read from the human's vanilla ROM at build time (the SA-1 base leaves them unchanged:
SITES.md "Player graphics", compared 2026-12-13); nothing of vanilla's pixels is read here.

gfx/player.toml:
    enabled = false                   # true = the hack assembles the hero (hooks + data); see the hack's player.toml
    palette = "hero"                  # small/big/cape: colours 6-15 -> CGRAM $86-$8F (colours 1-5 are not ours)
    fire_palette = "hero_fire"        # fire form, same index layout
    [slots]
    "big.p00" = "hero_big.stand"      # pose slot -> <sprite>.<frame>; unmapped slots show the test pattern

    [table_patch]                     # pose table bytes the hack's ROM hook changes; slots follow them
    "small.p2A" = [0x50, 0x3E]        # [DATA_00E00C byte, DATA_00E0CC byte] (must equal the src/hooks/ bytes:
                                      # build/gfx/player/table_patch.bin, checked by a test against the ROM)

    [overworld]                       # the map figure: core/rf/art/player_ow.py, gfx/PLAYER.md "Overworld"
    palette = "hero_ow"               # colours 8-15 -> CGRAM $A8-$AF
    [overworld.slots]
    "ow.down0" = "hero_ow.down0"      # unmapped map tiles stay vanilla's (test flag: numbered blocks)

Slot keys: `<form>.pNN` body poses (16x32: top block over bottom block; form small/big/cape/shared, fire uses big;
a 16x16 frame draws the bottom block only, `<sprite>.<frame>@top` the top block), `cape.bNNN` (16x16 cape block at sheet tile NNN), `cape.tNNN` (8x8 cape
tile), `sp1.tNN` (8x8 OBJ tile NN in SP1), `smallshared.pNN` (the small form's variant of shared pose NN: see SWAP).

ANIM (screwloose spikes/player-frames.md): extra animation frames beyond vanilla's poses. `<form>.<action><i>` keys
(form small/big; cape and fire show big's) map 16x32 (or 16x16 = bottom half) frames; the engine (src/player/anim.asm
+ uberasm/gamemode/player_anim.asm) picks one per frame and points the player's two body blocks at it. An undrawn
frame is the art of the vanilla pose slot it stands in for (ANIM_FALLBACK), so nothing looks broken. Timing:
    [anim.walk]                       # actions: idle walk run lean jump skid turn (ANIMS: defaults)
    frames = 6                        # how many frames (jump is always 3: rise, peak, fall)
    px = [4, 4, 4, 4, 4, 4]           # walk/run: pixels travelled per frame (1-15); others: ticks = [...] (1-255)
    small_px = [3, 3, 3, 3, 3, 3]     # optional per-form override (small_ticks / big_px / big_ticks)
    [anim]
    peak = 16                         # jump: |Y speed| below this shows the peak frame (rise above, fall below)

SWAP: poses >= $3D read the tables without TilesetIndex (bank_00.asm:11398-11403), so their blocks are one per pose
for every form. The hack swaps the small variants of those blocks into MarioGraphics while `$19` is 0 (UberASM). Only
blocks no small-form pose shows can swap: not small.pNN's blocks, not the grow image $46 (`GrowingAniImgs`, big's
stand, shown in small form during grow/shrink, bank_00.asm:9438-9447). Swap blocks are keyed `ALT + sheet tile`;
an unmapped `smallshared` block is a copy of the armour drawing (no visual change until the artist draws it).
"""
from __future__ import annotations

import re
import tomllib
from dataclasses import dataclass
from pathlib import Path

from ..errors import RfError
from ..hack import Hack
from . import pipeline, snes
from .palette import Palette

SHEET_TILES = 0x5D00 // 32                    # MarioGraphics size (rammap.asm:2092): 744 tiles
FIRST_OWN = 6                                 # palette indices 6-15 are the player's ($86-$8F); 1-5 are level colours
FORMS = {"small": (0x00, 0x3D), "big": (0x46, 0x3D), "cape": (0x83, 0x3D), "shared": (0x3D, 9)}
GROW_IMG = 0x46                               # GrowingAniImgs pose $46 = table index $46 (big stand), any form
ALT = 0x1000                                  # key offset of the small variant of a shared-pose block (SWAP)
FORM_BASE = {"small": 0x00, "big": 0x46, "cape": 0x83}   # TilesetIndex (bank_00.asm:11108-11109)

# vanilla table addresses (SMWDisX bank_00.asm, SMW_U.sym), LoROM bank $00
T_TOP, T_BOT, T_EXP, T_8X8 = 0x00E00C, 0x00E0CC, 0x00DF1A, 0x00DFDA   # E00C, E0CC, TileExpansion_, Mario8x8Tiles
T_CAPE_X, T_CAPE, T_CAPE_POSE = 0x00E18E, 0x00E1D4, 0x00E23A


def lorom(a: int) -> int:
    return ((a >> 16) & 0x7F) * 0x8000 + (a & 0x7FFF)


def block_tile(t: int) -> int:
    """Sheet tile of the 16x16 block a DATA_00E00C/E0CC byte names (CODE_00F636, bank_00.asm:13558-13580)."""
    return 2 * (t & 7) + 32 * (t >> 4) + (512 if t & 8 else 0)


@dataclass
class Slot:
    key: str
    w: int
    h: int
    tiles: list[tuple[int, int, int]]          # (dest tile, x, y) of each 8x8 inside the frame; dest = sheet or SP1
    sp1: bool = False
    note: str = ""


DYNAMIC = set(range(0x00, 0x0A)) | set(range(0x10, 0x1A)) | {0x7F}   # OBJ tiles MarioGFXDMA rewrites (:4551-4610)


def static(t: int) -> bool:
    """A Mario8x8Tiles entry that names a fixed SP1 tile (>= $80 = not drawn; dynamic tiles come from the sheet)."""
    return t < 0x80 and t not in DYNAMIC


def patch_index(key: str) -> int:
    """Table index of a `[table_patch]` key `<form>.pNN` (small/big/cape: pose + TilesetIndex; shared: the pose)."""
    form, _, p = key.partition(".p")
    if form == "shared" or form not in FORM_BASE or len(p) != 2:
        raise RfError(f"player.toml [table_patch]: {key}: use small/big/cape.pNN with a pose below $3D")
    pose = int(p, 16)
    if pose >= 0x3D:
        raise RfError(f"player.toml [table_patch]: {key}: poses >= $3D are shared (bank_00.asm:11398-11403)")
    return FORM_BASE[form] + pose


def tables(rom: bytes, patch: dict | None = None) -> tuple[bytearray, bytearray]:
    """DATA_00E00C / DATA_00E0CC as the hack's ROM has them: vanilla's, plus player.toml [table_patch]."""
    top, bot = bytearray(rom[lorom(T_TOP):lorom(T_TOP) + 0xC0]), bytearray(rom[lorom(T_BOT):lorom(T_BOT) + 0xC0])
    for key, (a, b) in (patch or {}).items():
        y = patch_index(key)
        top[y], bot[y] = a, b
    return top, bot


def patch_bytes(rom: bytes, patch: dict | None) -> bytes:
    """table_patch.bin: per changed byte `dl SNES address, db value` (a test compares the ROM with it)."""
    top, bot = tables(rom, patch)
    v_top, v_bot = tables(rom)
    out = b""
    for base, new, old in ((T_TOP, top, v_top), (T_BOT, bot, v_bot)):
        for y in range(0xC0):
            if new[y] != old[y]:
                out += (base + y).to_bytes(3, "little") + bytes([new[y]])
    return out


def blocks_of(top: bytes, bot: bytes, y: int) -> set[int]:
    return {block_tile(top[y]), block_tile(bot[y])}


def swap_blocks(top: bytes, bot: bytes) -> list[int]:
    """Shared-pose blocks that no small-form pose shows (SWAP in the module doc), in sheet order."""
    shared = set().union(*(blocks_of(top, bot, y) for y in range(0x3D, 0x46)))
    small = set().union(*(blocks_of(top, bot, y) for y in list(range(0x3D)) + [GROW_IMG]))
    quad = lambda b: {b, b + 1, b + 16, b + 17}
    small_tiles = set().union(*(quad(b) for b in small))
    return sorted(b for b in shared if not quad(b) & small_tiles)


def slots(rom: bytes, patch: dict | None = None) -> dict[str, Slot]:
    r = lambda a, n: rom[lorom(a):lorom(a) + n]
    top, bot = tables(rom, patch)
    exp, m8 = r(T_EXP, 0xC0), r(T_8X8, 0x32)
    swap = set(swap_blocks(top, bot))
    out: dict[str, Slot] = {}
    for form, (base, n) in list(FORMS.items()) + [("smallshared", (0x3D, 9))]:
        for p in range(n):
            y = base + p
            pose = p if form not in ("shared", "smallshared") else y
            a, b = block_tile(top[y]), block_tile(bot[y])
            if form == "smallshared":
                a, b = (x + ALT if x in swap else x for x in (a, b))
            tiles = [(a, 0, 0), (a + 1, 8, 0), (a + 16, 0, 8), (a + 17, 8, 8),
                     (b, 0, 16), (b + 1, 8, 16), (b + 16, 0, 24), (b + 17, 8, 24)]
            extra = [m8[exp[y] + 2 + i] for i in (0, 1) if exp[y] and static(m8[exp[y] + 2 + i])]
            note = "+ SP1 " + " ".join(f"${t:02X}" for t in extra) if extra else ""
            if form == "smallshared":
                note = "small form's own: " + (" ".join(f"${x & 0xFFF:03X}" for x in (a, b) if x >= ALT) or "none")
            out[f"{form}.p{pose:02X}"] = Slot(f"{form}.p{pose:02X}", 16, 32, tiles, note=note)
    # cape: groups of DATA_00E1D4.. at the offsets in DATA_00E18E (fields: hidden bits, 16x16, _5, 8x8, _E)
    cx, cd = r(T_CAPE_X, 0x46), r(T_CAPE, 0x48)   # the last group runs into DATA_00E21A
    big16, small8, sp1 = set(r(T_CAPE_POSE, 0x2C)), set(), set()
    for x in sorted(set(cx)):
        hid, c16, c8, e = cd[x], cd[x + 1], cd[x + 3], cd[x + 4]
        if not hid & 0x81 and c16 >= 4:
            big16.add(c16)
        if not hid & 0x01 if hid & 0x80 else not hid & 0x02:
            small8.add(c8)
        if not hid & (0x02 if hid & 0x80 else 0x04) and e < 0x32 and static(m8[e]):
            sp1.add(m8[e])
    for t in sorted(big16):
        out[f"cape.b{t:03X}"] = Slot(f"cape.b{t:03X}", 16, 16, [(t, 0, 0), (t + 1, 8, 0), (t + 16, 0, 8), (t + 17, 8, 8)])
    for t in sorted(small8):
        out[f"cape.t{t:03X}"] = Slot(f"cape.t{t:03X}", 8, 8, [(t, 0, 0)])
    # static SP1 tiles: body extras (TileExpansion_ groups), cape pieces, the fireball (bank_02.asm:4379). Only the
    # fireball is shared with a vanilla sprite (jumping fire piranha, extended sprite $0B: PLAYER.md decision 4)
    for y in range(0xC0):
        if exp[y]:
            sp1 |= {m8[exp[y] + 2 + i] for i in (0, 1) if static(m8[exp[y] + 2 + i])}
    sp1 |= {0x2C, 0x2D}
    for t in sorted(sp1):
        out[f"sp1.t{t:02X}"] = Slot(f"sp1.t{t:02X}", 8, 8, [(t, 0, 0)], sp1=True,
                                    note="fireball (sprite palette 2; the jumping fire piranha's too, decision 4)"
                                    if t in (0x2C, 0x2D) else "")
    return out


# ------------------------------------------------------------------------------------------- test pattern
FONT = {  # 3x5 hex digits, drawn for this pattern
    "0": "111101101101111", "1": "010110010010111", "2": "111001111100111", "3": "111001111001111",
    "4": "101101111001001", "5": "111100111001111", "6": "111100111101111", "7": "111001001001001",
    "8": "111101111101111", "9": "111101111001111", "A": "010101111101101", "B": "110101110101110",
    "C": "111100100100111", "D": "110101101101110", "E": "111100111100111", "F": "111100111100100",
}
BG = {"small": 7, "big": 8, "cape": 11, "shared": 10, "smallshared": 10, "capeb": 12, "capet": 12, "sp1": 14}
INK, TEXT = 6, 9


def pattern(w: int, h: int, label: str, bg: int) -> list[list[int]]:
    g = [[INK if x in (0, w - 1) or y in (0, h - 1) else bg for x in range(w)] for y in range(h)]
    x0, y0 = (w - (4 * len(label) - 1)) // 2, (h - 5) // 2
    for i, ch in enumerate(label):
        for k, bit in enumerate(FONT[ch]):
            if bit == "1":
                g[y0 + k // 3][x0 + 4 * i + k % 3] = TEXT
    return g


def pattern_tiles(sl: dict[str, Slot]) -> dict[tuple[bool, int], list[list[int]]]:
    """One numbered square per 16x16 block (its sheet tile in hex) and per lone 8x8 tile; bodies first."""
    out: dict[tuple[bool, int], list[list[int]]] = {}
    for s in sl.values():
        kind = s.key.split(".")[0]
        groups = [s.tiles[i:i + 4] for i in range(0, len(s.tiles), 4)] if s.w == 16 else [s.tiles]
        for grp in groups:
            if all((s.sp1, t) in out for t, _, _ in grp) or grp[0][0] >= ALT:
                continue
            first = grp[0][0]
            bg = BG["capeb" if kind == "cape" and s.w == 16 else "capet" if kind == "cape" else kind]
            if len(grp) == 4:
                big = pattern(16, 16, f"{first:03X}" if first > 0xFF else f"{first:02X}", bg)
                for t, x, y in grp:
                    ox, oy = x % 16, y % 16
                    out.setdefault((s.sp1, t), [row[ox:ox + 8] for row in big[oy:oy + 8]])
            else:
                out.setdefault((s.sp1, first), pattern(8, 8, f"{first & 0xFF:02X}", bg))
    return out


# ------------------------------------------------------------------------------------------- animation frames
ANIM_FORMS = ("small", "big")                 # $19 = 0 / not 0: cape and fire draw big's frames (SMW-094)
# action code = position + 1 (src/player/anim.asm !anim_a_*); default count, timing kind, default timing
ANIMS = [
    ("idle", 4, "ticks", [40, 12, 40, 12]),   # standing still: slow breathe
    ("walk", 6, "px", [4, 4, 4, 4, 4, 4]),    # vanilla poses 0-2 while moving: pixels of travel per frame
    ("run", 6, "px", [6, 6, 6, 6, 6, 6]),     # vanilla poses 4-6 (P-speed run, bank_00.asm:9298-9300)
    ("lean", 1, "ticks", [6]),                # shown once when a run starts, then the run cycle
    ("jump", 3, None, [0, 0, 0]),             # vanilla air poses $0B/$24: rise, peak, fall by Y speed
    ("skid", 1, "ticks", [8]),                # vanilla pose $0D (PlayerTurningPose, bank_00.asm:10063-10070)
    ("turn", 2, "ticks", [4, 4]),             # once, after a skid or a direction flip on the ground
]
ANIM_SMALL_PX = {"walk": [3, 3, 3, 3, 3, 3], "run": [5, 5, 5, 5, 5, 5]}   # small strides (shorter legs)
# vanilla pose slots an undrawn frame copies, cycled; walk/run in vanilla's order ($13DB counts down, :9271-9290)
ANIM_FALLBACK = {
    "small": {"idle": [0x00], "walk": [0x01, 0x00], "run": [0x05, 0x04], "lean": [0x04],
              "jump": [0x0B, 0x0B, 0x24], "skid": [0x0D], "turn": [0x0D, 0x00]},
    "big": {"idle": [0x00], "walk": [0x02, 0x01, 0x00], "run": [0x06, 0x05, 0x04], "lean": [0x04],
            "jump": [0x0B, 0x0B, 0x24], "skid": [0x0D], "turn": [0x0D, 0x00]},
}
ANIM_KEY = re.compile(r"^(small|big)\.(" + "|".join(a for a, *_ in ANIMS) + r")(\d+)$")
ANIM_CELLS = [(0, 0), (8, 0), (0, 8), (8, 8), (0, 16), (8, 16), (0, 24), (8, 24)]   # buffer order (player_anim.asm)


@dataclass
class Anim:
    name: str
    code: int                                  # 1..7
    count: int
    kind: str | None
    times: dict[str, list[int]]                # per form, already in engine units (px * 16 or ticks)


def anim_layout(cfg: dict) -> tuple[list[Anim], int, list[str]]:
    """The actions with their frame counts and timing, the jump peak band, and config errors."""
    acfg, out, errors = cfg.get("anim", {}), [], []
    for i, (name, n0, kind, t0) in enumerate(ANIMS):
        c = acfg.get(name, {})
        n = c.get("frames", n0)
        if name == "jump" and n != 3:
            errors.append("player.toml [anim.jump]: frames is always 3 (rise, peak, fall)")
            n = 3
        if not 1 <= n <= 16:
            errors.append(f"player.toml [anim.{name}]: frames must be 1-16")
            n = n0
        times = {}
        for form in ANIM_FORMS:
            if kind is None:
                times[form] = [0] * n
                continue
            dflt = ANIM_SMALL_PX.get(name, t0) if form == "small" and kind == "px" else t0
            t = c.get(f"{form}_{kind}", c.get(kind))
            if t is None:
                t = (dflt * n)[:n]                      # the default pattern, repeated to the frame count
            lo, hi = (1, 15) if kind == "px" else (1, 255)
            if len(t) != n or not all(isinstance(v, int) and lo <= v <= hi for v in t):
                errors.append(f"player.toml [anim.{name}]: {form} {kind} needs {n} values {lo}-{hi}, got {t}")
                t = [lo] * n
            times[form] = [v * 16 if kind == "px" else v for v in t]
        out.append(Anim(name, i + 1, n, kind, times))
    peak = acfg.get("peak", 16)
    if not isinstance(peak, int) or not 1 <= peak <= 127:
        errors.append("player.toml [anim] peak must be 1-127 (Y speed units)")
        peak = 16
    return out, peak, errors


def anim_keys(layout: list[Anim]) -> list[tuple[str, str, Anim, int]]:
    """(key, form, action, frame index) for every animation frame, in ROM order (small first)."""
    return [(f"{f}.{a.name}{i}", f, a, i) for f in ANIM_FORMS for a in layout for i in range(a.count)]


def anim_frames(h: Hack, cfg: dict, sl: dict[str, Slot], tiles: dict) -> tuple[dict[str, list], set[str], list[str]]:
    """{key: 16x32 grid}: the drawn frame where [slots] maps the key, else the vanilla pose slot's art; plus errors."""
    layout, _, errors = anim_layout(cfg)
    mapped = {k: v for k, v in cfg.get("slots", {}).items() if ANIM_KEY.match(k)}
    keys = anim_keys(layout)
    known = {k for k, *_ in keys}
    errors += [f"player.toml: {k}: no such animation frame (frame counts: [anim.*] frames)"
               for k in mapped if k not in known]
    names = sorted({v.split(".")[0] for v in mapped.values()})
    ss, errs = pipeline.sprites(h, names) if names else ([], [])
    errors += errs
    by_name = {s.name: s for s in ss}
    out: dict[str, list] = {}
    for key, form, a, i in keys:
        if key in mapped:
            spr, _, fr = mapped[key].partition(".")
            if spr not in by_name or fr not in by_name[spr].frames:
                errors.append(f"player.toml: {key} -> {mapped[key]}: no such sprite frame in gfx/sprites/")
                continue
            g = by_name[spr].frames[fr]
            if (len(g[0]), len(g)) == (16, 16):
                g = [[0] * 16 for _ in range(16)] + [list(r) for r in g]
            elif (len(g[0]), len(g)) != (16, 32):
                errors.append(f"{mapped[key]}: is {len(g[0])}x{len(g)}, {key} needs 16x32 (or 16x16 = bottom half)")
                continue
            if any(0 < v < FIRST_OWN for row in g for v in row):
                errors.append(f"{mapped[key]}: uses palette colours 1-5; the player owns only 6-15 (CGRAM $86-$8F)")
            out[key] = g
        else:
            fb = ANIM_FALLBACK[form][a.name]
            s = sl[f"{form}.p{fb[i % len(fb)]:02X}"]
            g = [[0] * 16 for _ in range(32)]
            for t, x, y in s.tiles:
                for yy, row in enumerate(tiles[(False, t)]):
                    g[y + yy][x:x + 8] = row
            out[key] = g
    return out, set(mapped) & known, errors


def anim_bins(cfg: dict, frames: dict[str, list]) -> tuple[bytes, bytes, int]:
    """anim.bin (256 bytes per frame: 8 tiles in ANIM_CELLS order), anim_tab.bin, frames per form."""
    layout, peak, _ = anim_layout(cfg)
    keys = anim_keys(layout)
    data = b"".join(snes.encode_tile([row[x:x + 8] for row in frames[k][y:y + 8]], 4)
                    for k, *_ in keys for x, y in ANIM_CELLS)
    total = sum(a.count for a in layout)
    base, count, acc = [0] * 8, [0] * 8, 0
    for a in layout:
        base[a.code], count[a.code], acc = acc, a.count, acc + a.count
    times = [t for f in ANIM_FORMS for a in layout for t in a.times[f]]
    tab = bytes(base + count + [peak]) + bytes(32 - 17) + bytes(times)
    return data, tab, total


# ------------------------------------------------------------------------------------------- build
def config(h: Hack) -> dict:
    f = h.dir / "gfx" / "player.toml"
    return tomllib.loads(f.read_text()) if f.exists() else {}


def own_colours(p: Palette, where: str) -> bytes:
    if len(p.rgb) != 15:
        raise RfError(f"{where}: palette {p.name} needs 15 colours (1-5 reserved placeholders, 6-15 the player's)")
    return b"".join(w.to_bytes(2, "little") for w in p.words()[FIRST_OWN:16])


def assemble(h: Hack, cfg: dict, sl: dict[str, Slot]) -> tuple[dict, list[str]]:
    """{(sp1, tile): 8x8 grid}: drawn frames where mapped, the test pattern elsewhere; plus conflict errors."""
    tiles = pattern_tiles(sl)
    owner: dict[tuple[bool, int], tuple[str, list]] = {}
    errors = []
    mapped = cfg.get("slots", {})
    names = sorted({v.split(".")[0] for v in mapped.values()})
    ss, errs = pipeline.sprites(h, names) if names else ([], [])
    errors += errs
    by_name = {s.name: s for s in ss}
    for key, ref in sorted(mapped.items()):
        if ANIM_KEY.match(key):                 # animation frames: anim_frames()
            continue
        if key not in sl:
            errors.append(f"player.toml: unknown slot {key} (see gfx/PLAYER.md)")
            continue
        ref, _, where = ref.partition("@")          # "<sprite>.<frame>@top": a 16x16 frame for the top block
        spr, _, fr = ref.partition(".")
        if spr not in by_name or fr not in by_name[spr].frames:
            errors.append(f"player.toml: {key} -> {ref}: no such sprite frame in gfx/sprites/")
            continue
        s, g = sl[key], by_name[spr].frames[fr]
        draw = s.tiles
        if where not in ("", "top"):
            errors.append(f"player.toml: {key} -> {ref}@{where}: only @top is known")
            continue
        if s.h == 32 and (len(g[0]), len(g)) == (16, 16):       # a 16x16 frame on a body slot: one block
            draw = s.tiles[:4] if where == "top" else [(t, x, y - 16) for t, x, y in s.tiles[4:]]
        elif (len(g[0]), len(g)) != (s.w, s.h):
            errors.append(f"{ref}: is {len(g[0])}x{len(g)}, slot {key} needs {s.w}x{s.h} (body slots: or 16x16)")
            continue
        if any(0 < v < FIRST_OWN for row in g for v in row):
            errors.append(f"{ref}: uses palette colours 1-5; the player owns only 6-15 (CGRAM $86-$8F)")
        for t, x, y in draw:
            px = [row[x:x + 8] for row in g[y:y + 8]]
            k = (s.sp1, t)
            if k in owner and owner[k][1] != px:
                errors.append(f"{key} and {owner[k][0]} share {'SP1' if s.sp1 else 'sheet'} tile ${t:03X} but draw "
                              f"it differently (gfx/PLAYER.md 'Shared blocks')")
            owner.setdefault(k, (key, px))
            tiles[k] = px
    for s in sl.values():                   # undrawn small variants: the armour drawing (SWAP)
        for t, _, _ in s.tiles:
            if t >= ALT and (False, t) not in owner:
                tiles[(False, t)] = tiles[(False, t - ALT)]
    return tiles, errors


def runs(ts: list[int]) -> list[tuple[int, int]]:
    out: list[list[int]] = []
    for t in sorted(ts):
        if out and out[-1][0] + out[-1][1] == t:
            out[-1][1] += 1
        else:
            out.append([t, 1])
    return [(a, n) for a, n in out]


def build(h: Hack) -> list[Path]:
    cfg = config(h)
    if not cfg:
        return []
    rom = h.pack.verify_rom()
    patch = cfg.get("table_patch", {})
    sl = slots(rom, patch)
    tiles, errors = assemble(h, cfg, sl)
    pdir = h.dir / "gfx" / "palettes"
    pals = []
    for k in ("palette", "fire_palette"):
        try:
            pals.append(own_colours(Palette.load(pdir / f"{cfg[k]}.toml"), f"player.toml {k}"))
        except (KeyError, FileNotFoundError, ValueError) as ex:
            errors.append(f"player.toml {k}: {ex}")
    frames, _, errs = anim_frames(h, cfg, sl, tiles)
    errors += errs + anim_layout(cfg)[2]
    from . import player_ow
    ow_files, ow_asm, ow_errors = player_ow.build(h, cfg, rom)     # the map figure: gfx/PLAYER.md "Overworld"
    errors += ow_errors
    if errors:
        raise RfError("player gfx:\n  - " + "\n  - ".join(errors))
    anim, anim_tab, anim_total = anim_bins(cfg, frames)
    sheet = sorted(t for sp, t in tiles if not sp and t < ALT)
    sp1 = sorted(t for sp, t in tiles if sp)
    swap = swap_blocks(*tables(rom, patch))
    rows = [(b + 16 * r, r) for b in swap for r in (0, 1)]       # two 64-byte rows per 16x16 block
    if sheet[-1] >= SHEET_TILES:
        raise RfError(f"player gfx: sheet tile ${sheet[-1]:X} is outside MarioGraphics")
    rs = runs(sheet)
    out = h.build_dir / "gfx" / "player"
    out.mkdir(parents=True, exist_ok=True)
    data = b"".join(snes.encode_tile(tiles[(False, t)], 4) for t in sheet)
    files = {
        "tiles.bin": data,
        "runs.bin": b"".join((0x2000 + a * 32).to_bytes(2, "little") + (n * 32).to_bytes(2, "little") for a, n in rs)
                    + b"\0\0\0\0",
        "sp1.bin": b"".join(bytes([t]) for t in sp1) + b"".join(snes.encode_tile(tiles[(True, t)], 4) for t in sp1),
        # PlayerColors layout (Mario, Luigi, Mario fire, Luigi fire): player 2 gets the same hero
        "palettes.bin": pals[0] + pals[0] + pals[1] + pals[1],
        # SWAP: WRAM address of each 64-byte row (2 per block), dw 0; then the rows small, then the rows armour
        "swap.bin": b"".join((0x2000 + t * 32).to_bytes(2, "little") for t, _ in rows) + b"\0\0"
                    + b"".join(snes.encode_tile(tiles[(False, t + ALT + i)], 4) for t, _ in rows for i in (0, 1))
                    + b"".join(snes.encode_tile(tiles[(False, t + i)], 4) for t, _ in rows for i in (0, 1)),
        "table_patch.bin": patch_bytes(rom, patch),
        "anim.bin": anim,                       # ANIM: 256 bytes per frame, small's then big's
        "anim_tab.bin": anim_tab,               # base[8] count[8] peak, pad to 32, then timing per frame
        **ow_files,
    }
    paths = []
    for name, b in files.items():
        (out / name).write_bytes(b)
        paths.append(out / name)
    asm = out / "player.asm"
    asm.write_text(
        "; generated by ./rf art player from gfx/player.toml (core/rf/art/player.py); do not edit\n"
        f"!player_enabled = {1 if cfg.get('enabled') else 0}\n"
        f"!player_tiles_bytes = {len(data)}    ; {len(sheet)} sheet tiles in {len(rs)} runs\n"
        f"!player_runs_bytes = {len(files['runs.bin'])}\n"
        f"!player_sp1_count = {len(sp1)}\n"
        f"!player_swap_rows = {len(rows)}    ; small/armour variants of {len(swap)} shared-pose blocks: "
        + " ".join(f"${b:03X}" for b in swap) + "\n"
        f"!player_anim_total = {anim_total}    ; animation frames per form (small, then big: spikes/player-frames.md)\n"
        f"!player_anim_bytes = {len(anim)}\n" + ow_asm)
    paths.append(asm)
    return paths


# ------------------------------------------------------------------------------------------- review
def preview(h: Hack) -> Path:
    """build/review/player.png: every body pose per form, plus cape and SP1 pieces, 4x, in the hero palettes."""
    from PIL import Image, ImageDraw
    cfg = config(h)
    sl = slots(h.pack.verify_rom(), cfg.get("table_patch", {}))
    tiles, errors = assemble(h, cfg, sl)
    if errors:
        raise RfError("player gfx:\n  - " + "\n  - ".join(errors))
    mapped = cfg.get("slots", {})
    pdir = h.dir / "gfx" / "palettes"
    pal = {k: Palette.load(pdir / f"{cfg[k]}.toml") for k in ("palette", "fire_palette")}
    S, COLS = 4, 16
    rows = [("small", "palette"), ("big", "palette"), ("big", "fire_palette"), ("cape", "palette"),
            ("shared", "palette"), ("smallshared", "palette"), ("cape.", "palette"), ("sp1.", "palette")]
    lines = []
    for form, pk in rows:
        pieces = form.endswith(".")
        keys = [k for k in sl if (k.startswith(form) and ".p" not in k if pieces else k.startswith(form + ".p"))]
        lines.append((f"{form.rstrip('.')}{' (fire)' if pk == 'fire_palette' else ''}", pk, keys))
    frames, drawn, errs = anim_frames(h, cfg, sl, tiles)
    if errs:
        raise RfError("player gfx:\n  - " + "\n  - ".join(errs))
    akeys = anim_keys(anim_layout(cfg)[0])
    for form in ANIM_FORMS:
        lines.append((f"anim {form} (= marks a vanilla-slot stand-in)", "palette", [k for k, f, *_ in akeys if f == form]))
    cell = 18 * S
    height = sum(((len(k) + COLS - 1) // COLS) * (36 * S) + 14 for _, _, k in lines)
    im = Image.new("RGB", (COLS * cell, height), (40, 44, 52))
    d = ImageDraw.Draw(im)
    y0 = 0
    for title, pk, keys in lines:
        d.text((2, y0), title, fill=(255, 255, 255))
        y0 += 14
        colours = [(0, 0, 0)] + pal[pk].rgb
        for i, k in enumerate(keys):
            ox, oy = (i % COLS) * cell, y0 + (i // COLS) * 36 * S
            if k in frames:                 # an animation frame: one 16x32 grid
                for y, row in enumerate(frames[k]):
                    for x, v in enumerate(row):
                        if v:
                            d.rectangle([ox + x * S, oy + y * S, ox + (x + 1) * S - 1, oy + (y + 1) * S - 1],
                                        fill=colours[v])
                d.text((ox, oy + 32 * S), k.split(".")[1] + ("" if k in drawn else " ="), fill=(200, 200, 200))
                continue
            s = sl[k]
            for t, x, y in s.tiles:
                g = tiles[(s.sp1, t)]
                for yy in range(8):
                    for xx in range(8):
                        v = g[yy][xx]
                        if v:
                            d.rectangle([ox + (x + xx) * S, oy + (y + yy) * S, ox + (x + xx + 1) * S - 1,
                                         oy + (y + yy + 1) * S - 1], fill=colours[v])
            label = k.split(".")[1]
            if k.startswith("smallshared.") and k not in mapped and any(t >= ALT for t, _, _ in s.tiles):
                label += " =armour"         # undrawn small variant: a copy of the armour drawing
            d.text((ox, oy + s.h * S), label, fill=(200, 200, 200))
        y0 += ((len(keys) + COLS - 1) // COLS) * 36 * S
    path = h.build_dir / "review" / "player.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path)
    return path


def doc_table(h: Hack) -> str:
    """Markdown slot tables for gfx/PLAYER.md (./rf art player <hack> --doc)."""
    sl = slots(h.pack.verify_rom(), config(h).get("table_patch", {}))
    users: dict[tuple[bool, int], set[str]] = {}
    for s in sl.values():
        for t, _, _ in s.tiles:
            users.setdefault((s.sp1, t), set()).add(s.key)
    lines = []
    for form in ("small", "big", "cape", "shared", "smallshared"):
        lines += [f"\n### {form}\n", "| Slot | Top block | Bottom block | Shares a block with | Extra |", "|---|---|---|---|---|"]
        for k, s in sl.items():
            if not k.startswith(form + ".p"):
                continue
            a, b = s.tiles[0][0], s.tiles[4][0]
            name = lambda t: f"${t & 0xFFF:03X}" + ("s" if t >= ALT else "")
            shared = sorted(set().union(*(users[(False, t)] for t, _, _ in s.tiles)) - {k})
            lines.append(f"| `{k}` | {name(a)} | {name(b)} | {', '.join(shared[:6])}{' ...' if len(shared) > 6 else ''} "
                         f"| {s.note} |")
    lines += ["\n### cape and SP1 pieces\n", "| Slot | Size | Note |", "|---|---|---|"]
    for k, s in sl.items():
        if k.startswith(("cape.", "sp1.")):
            lines.append(f"| `{k}` | {s.w}x{s.h} | {s.note} |")
    from . import player_ow
    lines += ["\n### overworld\n", player_ow.doc_table(h.pack.verify_rom())]
    return "\n".join(lines) + "\n"
