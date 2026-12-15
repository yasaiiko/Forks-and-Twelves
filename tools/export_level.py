"""Converts one level into the runtime format loaded by the Godot engine.

Usage:  python tools/export_level.py <gamedata/data> <map_name> <out_dir>
        python tools/export_level.py gamedata/data all gamedata/levels
        python tools/export_level.py --composites gamedata/data gamedata/levels/map_hub   (rebuild Gaya only)

Writes <out_dir>/<map_name>/:
    level.json   materials, mesh surfaces and the 32x32 tile grid
    mat_*.png    one texture per material

level.json units are game units (one tile = 64), with game axes: X east, Y south, Z up.
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gx  # noqa: E402
import mapgeo  # noqa: E402
import remaster  # noqa: E402
import textures  # noqa: E402

GRID = 32
# BSP header facing byte -> engine facing (0 north, 1 east, 2 south, 3 west); inferred from all 13 levels.
FACING = {0: 3, 1: 1, 2: 0, 3: 2}
ENTITY_TYPES = {2: "monster", 3: "npc", 4: "seal", 6: "item", 7: "decoration", 8: "hazard", 9: "monster_stats",
                10: "breakable", 11: "food"}


# Script opcode names by number, from the interpreter's jump table (ARM9 0x0204E5B8, 120 cases).
# None = case without a debug name; EV_*LINE = one of the line (door/wall) operations.
OPCODES = {
    0: None,
    1: "EV_GOTO",
    2: "EV_CHANGEMAP",
    3: "EV_TRIGGER",
    4: "EV_MESSAGE",
    5: "EV_PAIN",
    6: "EV_*LINE",
    7: "EV_SHOW",
    8: "EV_DIALOG",
    9: "EV_GIVEMAP",
    10: "EV_PASSWORD",
    11: "EV_CHANGESTATE",
    12: "EV_LOCK",
    13: "EV_UNLOCK",
    14: "EV_TOGGLELOCK",
    15: "EV_*LINE",
    16: "EV_*LINE",
    17: "EV_*LINE",
    18: "EV_HIDE",
    19: "EV_CHANGESTATE",
    20: "EV_CHANGESTATE",
    21: "EV_{INC,DEC}STAT",
    22: "EV_{INC,DEC}STAT",
    23: "EV_REQSTAT",
    24: "EV_FORCEMESSAGE",
    25: "EV_ANIM",
    26: "EV_GIVEITEM",
    27: "EV_SAVEGAME",
    28: "EV_ABORTMOVE",
    29: "EV_SCREENSHAKE",
    30: "EV_CHANGEFLOORCOLOR",
    31: "EV_CHANGECEILCOLOR",
    32: "EV_ENABLEWEAPONS",
    33: "EV_OPENSTORE",
    34: "EV_CHANGESPRITE",
    35: "EV_SPAWNPARTICLES",
    36: "EV_REFRESHVIEW",
    37: "EV_WAIT",
    38: "EV_REQITEM",
    39: None,
    40: "EV_NOTE",
    41: "EV_ENDGAME",
    42: "EV_PLAYSOUND",
    43: None,
    44: "EV_WANDCHAT",
    45: "EV_WAKEMONSTER",
    46: "EV_LERPFLAT",
    47: None,
    48: "EV_LERPSPRITE",
    49: "EV_CHANGESTATE",
    50: "EV_SWITCHON",
    51: "EV_SWITCHOFF",
    52: "EV_TOGGLESWITCH",
    53: "EV_CAMERATIME",
    54: "EV_CAMERAKEY",
    55: None,
    56: None,
    57: None,
    58: "EV_LERPSPRITEPARAM",
    59: None,
    60: "EV_ACTIVATEFIREPIT",
    61: "EV_SHOWCHATBUBBLE",
    62: "EV_STARTCINEMATIC",
    63: "EV_ENDCINEMATIC",
    64: "EV_GLOBALFLOOR",
    65: "EV_GLOBALCEIL",
    66: "EV_OSCILLATEFLOOR",
    67: "EV_NAMEENTITY",
    68: "EV_MONSTERSTAT",
    69: "EV_MONSTERFLAGS",
    70: "EV_CLEARMONSTEREFFECTS",
    71: "EV_DEACTIVATE",
    72: "EV_UPDATEWEAPON",
    73: "EV_LERPBLOCK",
    74: "EV_TAKEITEM",
    75: "EV_LERPSPRITE",
    76: "EV_TRIGGER",
    77: None,
    78: "EV_QUELLWAND",
    79: "EV_AIMOVETO",
    80: "EV_SHOWCORPSE",
    81: "EV_GIVERELIQUARYLOOT",
    82: "EV_LERPSPRITESCALE",
    83: "EV_CRYSTALHEAL",
    84: "EV_AWARDSECRET",
    85: "EV_STEALGOLD",
    86: "EV_GAYAHEADFRAME",
    87: "EV_DAMAGEENTITY",
    88: "EV_SETDRAGONMOOD",
    89: "EV_ADJUSTDRAGONMOOD",
    90: "EV_AIGOAL",
    91: "EV_LEVELSCRIPT",
    92: "EV_FADEOUT",
    93: "EV_KNOCKBACK",
    94: "EV_REQMOOD",
    95: "EV_LERPSPRITE",
    96: "EV_LERPSPRITE",
    97: "EV_LERPBLOCK",
    98: "EV_SHOWHAMMERCUES",
    99: "EV_ENTITYFRAME",
    100: "EV_RESETCMDINDEX",
    101: "EV_SPAWNENTITYPARTICLES",
    102: "EV_ENDCOMBAT",
    103: "EV_SHOW",
    104: None,
    105: "EV_MARKTILE",
    106: "EV_LAUNCHFLAMES",
    107: "EV_TOUCHENTITIES",
    108: "EV_TURNPLAYERTO",
    109: "EV_RESPAWNMONSTER",
    110: "EV_UNMARKTILE",
    111: "EV_SET",
    112: "EV_TRIGGERIF",
    113: "EV_LERPSPRITETOOPENTILE",
    114: "EV_ABORTUNLESSTILEOPEN",
    115: None,
    116: None,
    117: None,
    118: "EV_REQITEM",
    119: "EV_LERPSPRITE",
}


def read_scripts(bsp: bytes):
    """Events and script bytecode after the decorations (layout traced from beginLoadMap):
    u32 n, n x 8 bytes (unknown) | u16 n_tiles, n_tiles x u16 tile index, n_tiles x u32 event word |
    u16 n_cmds, n_cmds x 9-byte commands (byte 0 opcode, byte 6 per-command trigger mask)."""
    p = 0x19
    for size in (10, 10):
        p += 2 + struct.unpack_from("<H", bsp, p)[0] * size
    n_things, n_decos = struct.unpack_from("<HH", bsp, p)
    p += 4 + 6 * n_things + 7 * n_decos
    n_a = struct.unpack_from("<I", bsp, p)[0]
    p += 4 + 8 * n_a
    n_tiles = struct.unpack_from("<H", bsp, p)[0]
    p += 2
    tiles = struct.unpack_from(f"<{n_tiles}H", bsp, p)
    p += 2 * n_tiles
    words = struct.unpack_from(f"<{n_tiles}I", bsp, p)
    p += 4 * n_tiles
    n_cmds = struct.unpack_from("<H", bsp, p)[0]
    p += 2
    cmds = [list(bsp[p + 9 * i:p + 9 * i + 9]) for i in range(n_cmds)]
    # Event word: bits 0-7 id, bits 8-19 first command x2, bits 20-30 command count, bit 31 flag.
    # Verified on every level: the blocks cover all commands exactly, without overlap.
    events = []
    for t, w in zip(tiles, words):
        start = ((w >> 8) & 0xFFF) >> 1
        count = (w >> 20) & 0x7FF
        events.append({"row": t // GRID, "col": t % GRID, "id": w & 0xFF, "start": start, "count": count,
                       "flags": w >> 31})
    return events, [{"op": c[0], "name": OPCODES.get(c[0]), "args": c[1:]} for c in cmds]


def read_lines(bsp: bytes):
    """BSP lines: (x1, y1, x2, y2) in game units, textures, flag bytes."""
    p = 0x19
    p += 2 + struct.unpack_from("<H", bsp, p)[0] * 10
    n = struct.unpack_from("<H", bsp, p)[0]
    p += 2
    out = []
    for i in range(n):
        r = bsp[p + 10 * i:p + 10 * i + 10]
        out.append({"x1": r[0] * 8, "y1": r[1] * 8, "x2": r[2] * 8, "y2": r[3] * 8, "tex": r[4],
                    "flags": list(r[6:10])})
    return out


DOOR_SHADER_BASE = 257  # line texture byte -> shader id (doors use 273-283)
DOOR_OPS = {"EV_*LINE", "EV_LOCK", "EV_UNLOCK", "EV_TOGGLELOCK"}


def door_lines(lines, commands):
    """Lines that scripts move (EV_*LINE) or lock, plus lines flagged 0x05 (door) in their first flag byte."""
    ids = {c["args"][0] | (c["args"][1] << 8) for c in commands if c["name"] in DOOR_OPS}
    ids |= {i for i, ln in enumerate(lines) if ln["flags"][0] == 5}
    return sorted(i for i in ids if i < len(lines))


def read_map_strings(data_root, name, language="English"):
    path = os.path.join(data_root, "strings", language, name + ".bin")
    if not os.path.isfile(path):
        return []
    return [s.decode("latin-1") for s in open(path, "rb").read().split(b"\0")]


def read_spawn(bsp: bytes):
    """Player start from the .bsp header: u16 tile index (row * 32 + col) at 0x11, facing byte at 0x13."""
    idx = struct.unpack_from("<H", bsp, 0x11)[0]
    return {"row": idx // GRID, "col": idx % GRID, "facing": FACING.get(bsp[0x13], 0)}


def read_entities(data_root):
    """entities.bin: u16 count + 16-byte defs. Returns {tile_id: def}; tile_id is the sprite/shader id."""
    raw = open(os.path.join(data_root, "entities.bin"), "rb").read()
    names = open(os.path.join(data_root, "strings", "English", "EntityStrings.bin"), "rb").read().split(b"\0")
    out = {}
    for i in range(struct.unpack_from("<H", raw, 0)[0]):
        tile, a, b, name, long_name, desc, kind, sub, param = struct.unpack_from("<6HBBH", raw, 2 + 16 * i)
        if tile == 0:
            continue
        label = names[name].decode("latin-1").replace("-", "") if name < len(names) else ""
        out[tile] = {"def": i, "name": label, "kind": ENTITY_TYPES.get(kind, str(kind)), "subtype": sub,
                     "param": param}
    return out


def item_names(data_root):
    """Item definitions by (subtype, item id), as EV_GIVEITEM / EV_TAKEITEM address them: "sub:id" -> name."""
    raw = open(os.path.join(data_root, "entities.bin"), "rb").read()
    names = open(os.path.join(data_root, "strings", "English", "EntityStrings.bin"), "rb").read().split(b"\0")
    out = {}
    for i in range(struct.unpack_from("<H", raw, 0)[0]):
        tile, a, b, name, long_name, desc, kind, sub, param = struct.unpack_from("<6HBBH", raw, 2 + 16 * i)
        if kind in (6, 11):
            label = names[long_name or name].decode("latin-1") if (long_name or name) < len(names) else ""
            out.setdefault(f"{sub}:{param}", label.replace("-", ""))
    return out


def floor_heights(chunks):
    """Lowest flat surface per tile, in game units (None where nothing is found)."""
    h = [None] * (GRID * GRID)
    for _, polys in chunks:
        for p in polys:
            zs = [v[2] for v in p.verts]
            if max(zs) - min(zs) > 0.5:
                continue
            cx = sum(v[0] for v in p.verts) / len(p.verts)
            cy = sum(v[1] for v in p.verts) / len(p.verts)
            r, c = int(cy // 64), int(cx // 64)
            if 0 <= r < GRID and 0 <= c < GRID:
                i = r * GRID + c
                h[i] = zs[0] if h[i] is None else min(h[i], zs[0])
    return [round(v, 2) if v is not None else 0 for v in h]


def read_tiles(bsp: bytes):
    """32x32 tile grid from the end of the .bsp: 4 bits per tile, low nibble first, row = Y."""
    raw = bsp[len(bsp) - 2560:len(bsp) - 2048]
    tiles = []
    for b in raw:
        tiles += [b & 15, b >> 4]
    return tiles


def read_things(bsp: bytes):
    """Placed things, as beginLoadMap reads them (ARM9 0x020430C4):
    u16 n_things, u16 n_decorations, n_things x {u8 x, u8 y, u8 type, u8 flags, u16 param},
    n_decorations x {u8 x, u8 y, u8 z, u8 type, u16 flags, u8 extra} (wall/ceiling mounted, with height)."""
    p = 0x19
    for size in (10, 10):  # BSP nodes, lines
        p += 2 + struct.unpack_from("<H", bsp, p)[0] * size
    n_things, n_decos = struct.unpack_from("<HH", bsp, p)
    p += 4
    out = []
    for i in range(n_things):
        x, y, kind, flags, param = struct.unpack_from("<BBBBH", bsp, p + 6 * i)
        out.append({"x": x * 8, "y": y * 8, "type": kind, "flags": flags, "tag": param})
    p += 6 * n_things
    for i in range(n_decos):
        x, y, z, kind, flags, extra = struct.unpack_from("<BBBBHB", bsp, p + 7 * i)
        out.append({"x": x * 8, "y": y * 8, "z": z, "type": kind, "flags": flags, "tag": extra})
    return out


def export_sprites(bank, tile_ids, out):
    """PNG strip per sprite: every animation frame of shader <tile_id>. Returns {tile_id: info}."""
    from PIL import Image

    info = {}
    for tid in sorted(tile_ids):
        frames = bank.shaders.get(tid)
        if not frames or not bank.texs[frames[0].texture].sprite:
            continue
        ims = [bank.image(f.texture, f.palette, True, pad=False) for f in sorted(frames, key=lambda f: f.frame)]
        w = max(im.width for im in ims)
        h = max(im.height for im in ims)
        strip = Image.new("RGBA", (w * len(ims), h), (0, 0, 0, 0))
        for k, im in enumerate(ims):
            strip.paste(im, (k * w + (w - im.width) // 2, h - im.height))  # bottom-centered
        png = f"sprite_{tid}.png"
        strip.save(os.path.join(out, png))
        info[tid] = {"texture": png, "frames": len(ims), "frame_w": w, "frame_h": h}
    return info


# Gaya, the dragon of the hub, is not one picture: her shader (185) draws its frames as separate pieces (tail,
# two wings, body) plus the head of shader 186 (front, profile, roaring), each with its own offset and a slow
# sway (ARM9 0x0204338C loads 184/186/232 with her). The bytecode offsets are not fully decoded, so the pieces
# are laid out here by eye: (shader, frame, x right, y up, mirrored), bottom-centered on the body.
GAYA_PARTS = [(185, 1, -44, 48, False), (185, 2, 50, 50, True), (185, 0, -92, 0, False), (185, 3, 0, 0, False),
              (186, 0, 16, 70, False)]
GAYA_SWAY = [(0, 0), (4, 1)]  # per idle frame: wings lift, head bobs (pixels)


def composite_sprites(bank, out, info):
    """Replaces sprite_185.png by the whole dragon, two breathing frames. Updates info[185]."""
    from PIL import Image, ImageOps

    if 185 not in info or 186 not in bank.shaders:
        return
    def frames(t):
        return [bank.image(f.texture, f.palette, True, pad=False).convert("RGBA")
                for f in sorted(bank.shaders[t], key=lambda f: f.frame)]
    pieces = {185: frames(185), 186: frames(186)}
    W, H = 400, 300
    shots = []
    for wing, head in GAYA_SWAY:
        c = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        for t, k, x, y, flip in GAYA_PARTS:
            im = pieces[t][k]
            if flip:
                im = ImageOps.mirror(im)
            dy = wing if k in (1, 2) and t == 185 else head if t == 186 else 0
            c.alpha_composite(im, (W // 2 + x - im.width // 2, H - (y + dy) - im.height))
        shots.append(c)
    box = None
    for c in shots:
        b = c.getbbox()
        box = b if box is None else (min(box[0], b[0]), min(box[1], b[1]), max(box[2], b[2]), max(box[3], b[3]))
    half = max(W // 2 - box[0], box[2] - W // 2)  # symmetric about the body, so it stands where Gaya stands
    crop = (W // 2 - half, box[1], W // 2 + half, H)
    shots = [c.crop(crop) for c in shots]
    # A painted Gaya made for this project (gamedata/ui/gaya_painted.png, cut by tools/icon_sheet.py --logo)
    # replaces the pieces: reduced to the DS sprite's width, 64 colours; the second frame breathes (chest up).
    painted = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(out))), "ui", "gaya_painted.png")
    if os.path.isfile(painted):
        src = Image.open(painted).convert("RGBA")
        pw = shots[0].width
        ph = round(src.height * pw / src.width)
        base = src.resize((pw, ph), Image.BOX)
        alpha = base.getchannel("A").point(lambda v: 255 if v > 110 else 0)
        base = base.convert("RGB").quantize(64, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
        base.putalpha(alpha)
        breath = base.resize((pw, ph + 2), Image.NEAREST).crop((0, 2, pw, ph + 2))
        shots = [base, breath]
    fw, fh = shots[0].size
    strip = Image.new("RGBA", (fw * len(shots), fh), (0, 0, 0, 0))
    for i, c in enumerate(shots):
        strip.paste(c, (i * fw, 0))
    strip.save(os.path.join(out, "sprite_185.png"))
    info[185] = {"texture": "sprite_185.png", "frames": len(shots), "frame_w": fw, "frame_h": fh}
    # Her three heads (front, profile, roaring) for the store's portrait: gamedata/ui/gaya_head.png (+ _hd).
    ui = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(out))), "ui")
    # Painted heads (gaya_heads_sheet.jpg, made for the project) are kept when present.
    if os.path.isdir(ui) and not os.path.isfile(os.path.join(ui, "gaya_heads_sheet.jpg")):
        heads = Image.new("RGBA", (96 * 3, 96), (0, 0, 0, 0))
        for i, im in enumerate(pieces[186]):
            heads.paste(im, (i * 96 + (96 - im.width) // 2, 96 - im.height))
        heads.save(os.path.join(ui, "gaya_head.png"))
        try:
            import viewmodels
            hd = viewmodels.upscale_hd(heads, ui, "gaya_head")
            if hd is not None:
                hd.save(os.path.join(ui, "gaya_head_hd.png"))
        except Exception as e:  # the HD copy is optional (needs realesrgan)
            print("gaya_head HD skipped:", e)


def recomposite(data_root, level_dir):
    """Rebuilds the composite sprites of an exported level and updates its level.json."""
    bank = textures.TextureBank(data_root)
    path = os.path.join(level_dir, "level.json")
    level = json.load(open(path, encoding="utf-8"))
    info = {int(t["type"]): t["sprite"] for t in level["things"] if t.get("sprite")}
    composite_sprites(bank, level_dir, info)
    for t in level["things"]:
        if t.get("sprite") and int(t["type"]) in info:
            t["sprite"] = info[int(t["type"])]
    with open(path, "w", encoding="utf-8") as f:
        json.dump(level, f, separators=(",", ":"))


def prop_parts(bank, tile_id):
    """Model parts of a non-sprite thing, from its shader bytecode: 0x16 <a> 00 <alpha> <alpha> 00 sets the
    polygon alpha (0x1F opaque; glass uses 0x10), 0x17 <u16 shader> selects the texture, 0x1C <model> draws a
    model of models.bin (0xFF = none). Other opcodes are not decoded yet. Returns (model, shader, alpha) tuples."""
    frames = bank.shaders.get(tile_id)
    if not frames:
        return []
    code, parts, shader, alpha, i = frames[0].anim, [], tile_id, 1.0, 0
    while i < len(code):
        op = code[i]
        if op == 0x16 and i + 5 < len(code):
            alpha = min(1.0, code[i + 3] / 31.0)
            i += 6
            continue
        if op == 0x17 and i + 2 < len(code):
            shader = code[i + 1] | (code[i + 2] << 8)
            i += 7
            continue
        if op == 0x1C and i + 1 < len(code):
            if code[i + 1] < 61:
                parts.append((code[i + 1], shader, round(alpha, 2)))
            i += 2
            continue
        i += 1
    return parts


def export_panels(bank, things, out):
    """Flat panels: things whose shader is a plain (non-sprite) texture with no bytecode, such as the wooden
    Barricade (178). The original draws them as an upright quad along the line their three placements mark
    (flags 0 = start, 32 = middle, 128 = end). Writes panel_<id>.png and sets thing["panel"]."""
    for t in things:
        if t.get("sprite") or t.get("prop"):
            continue
        frames = bank.shaders.get(t["type"])
        if not frames or frames[0].anim or bank.texs[frames[0].texture].sprite:
            continue
        png = f"panel_{t['type']}.png"
        if True:  # cheap; always rewritten so fixes reach exported levels
            im = bank.image(frames[0].texture, frames[0].palette, True, pad=False)
            # Transparent texels take their neighbours' colour, so filtering never bleeds the DS key colour.
            filled = remaster._fill_transparent(im).convert("RGB")
            filled.putalpha(im.getchannel("A"))
            filled.save(os.path.join(out, png))
            remaster.normal_map(im).save(os.path.join(out, png[:-4] + "_n.png"))
        t["panel"] = png


SCONCES = (181, 3)  # a brazier in a stone niche (3 burns blue): frames 0-3 lit, 4 out


def export_sconces(bank, things, out):
    """Wall niches: the original draws them flat on the wall (bytecode 1C FE), so they are neither sprites nor
    models. Writes wall_<id>.png (a strip of the lit frames) with an _hd copy, and sets thing["wall_art"]."""
    import shutil
    from PIL import Image
    cache = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(out))), "hd_cache")  # same in every level
    made = {}
    for t in things:
        tid = t["type"]
        if tid not in SCONCES or tid not in bank.shaders:
            continue
        if tid not in made:
            ims = [bank.image(f.texture, f.palette, True).convert("RGBA")  # whole tile: its place on the wall
                   for f in sorted(bank.shaders[tid], key=lambda f: f.frame)[:4]]
            strip = Image.new("RGBA", (sum(im.width for im in ims), ims[0].height), (0, 0, 0, 0))
            for k, im in enumerate(ims):
                strip.paste(im, (k * im.width, 0))
            strip.save(os.path.join(out, f"wall_{tid}.png"))
            hd = os.path.join(cache, f"wall_{tid}_hd.png")
            if not os.path.exists(hd):
                try:
                    import viewmodels
                    os.makedirs(cache, exist_ok=True)
                    big = [viewmodels.upscale_hd(im, cache, f"wall_{tid}_{k}") for k, im in enumerate(ims)]
                    if None not in big:
                        wide = Image.new("RGBA", (sum(im.width for im in big), big[0].height), (0, 0, 0, 0))
                        for k, im in enumerate(big):
                            wide.paste(im, (k * im.width, 0))
                        wide.save(hd)
                except Exception as e:  # the HD copy is optional (needs realesrgan)
                    print(f"wall_{tid} HD skipped:", e)
            if os.path.exists(hd):
                shutil.copyfile(hd, os.path.join(out, f"wall_{tid}_hd.png"))
            made[tid] = {"texture": f"wall_{tid}.png", "frames": len(ims)}
        t["wall_art"] = made[tid]


def _mesh_faces(surfaces):
    """Vertical faces of the level mesh, bucketed by 32-unit cell of each vertex (for line_walls)."""
    import math
    out = {}
    for surf in surfaces:
        p = surf["pos"]
        for i in range(0, len(p) - 8, 9):
            tri = [p[i:i + 3], p[i + 3:i + 6], p[i + 6:i + 9]]
            u = [tri[1][k] - tri[0][k] for k in range(3)]
            v = [tri[2][k] - tri[0][k] for k in range(3)]
            n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
            nn = math.sqrt(sum(x * x for x in n))
            if nn == 0 or abs(n[2]) / nn > 0.2:
                continue
            for q in tri:
                out.setdefault((int(q[0] // 32), int(q[1] // 32)), []).append(tri)
    return out


def _line_in_mesh(line, faces) -> bool:
    import math
    mx, my = (line["x1"] + line["x2"]) / 2, (line["y1"] + line["y2"]) / 2
    for tri in faces.get((int(mx // 32), int(my // 32)), []) + faces.get((int(line["x1"] // 32), int(line["y1"] // 32)), []):
        pts = [(q[0], q[1]) for q in tri]
        for a in range(3):
            for b in range(a + 1, 3):
                (ax, ay), (bx, by) = pts[a], pts[b]
                dx, dy = bx - ax, by - ay
                ll = dx * dx + dy * dy
                if ll < 1:
                    continue
                t = max(0.0, min(1.0, ((mx - ax) * dx + (my - ay) * dy) / ll))
                if math.hypot(mx - ax - t * dx, my - ay - t * dy) < 2:
                    return True
    return False


def line_walls(bank, lines, door_ids, surfaces, tiles, floors, out):
    """Walls the original draws from BSP lines rather than the level mesh (like doors: shader 257 + line texture):
    textured, blocking lines with no mesh face on them. Without them some nooks open onto the void."""
    faces = _mesh_faces(surfaces)
    walls = []
    for i, ln in enumerate(lines):
        if not ln["tex"] or i in door_ids or ln["flags"][2] & 8 or _line_in_mesh(ln, faces):
            continue
        sid = DOOR_SHADER_BASE + ln["tex"]
        if sid not in bank.shaders:
            continue
        png = f"prop_door_{sid}.png"
        if not os.path.isfile(os.path.join(out, png)):
            im = bank.image(bank.shaders[sid][0].texture, bank.shaders[sid][0].palette, True)
            im.save(os.path.join(out, png))
            remaster.normal_map(im).save(os.path.join(out, png[:-4] + "_n.png"))
        mx, my = (ln["x1"] + ln["x2"]) / 2, (ln["y1"] + ln["y2"]) / 2
        nx, ny = ln["y2"] - ln["y1"], ln["x1"] - ln["x2"]  # normal: sample the floor on both sides
        length = max(1.0, (nx * nx + ny * ny) ** 0.5)
        side = []
        for s in (1, -1):
            r, c = int((my + s * ny / length * 16) // 64), int((mx + s * nx / length * 16) // 64)
            if 0 <= r < GRID and 0 <= c < GRID and not tiles[r * GRID + c] & 4:
                side.append(floors[r * GRID + c])
        walls.append({"line": i, "texture": png, "x1": ln["x1"], "y1": ln["y1"], "x2": ln["x2"], "y2": ln["y2"],
                      "floor": min(side) if side else 0.0})
    return walls


def add_panels(data_root, levels):
    """Adds the flat panels to already exported levels (python tools/export_level.py --panels <data> <levels>)."""
    import json
    bank = textures.TextureBank(data_root)
    for name in sorted(os.listdir(levels)):
        path = os.path.join(levels, name, "level.json")
        if not os.path.exists(path):
            continue
        level = json.load(open(path, encoding="utf-8"))
        export_panels(bank, level["things"], os.path.join(levels, name))
        bsp = open(os.path.join(data_root, "maps", name + ".bsp"), "rb").read()
        lines = read_lines(bsp)
        level["line_walls"] = line_walls(bank, lines, {d["line"] for d in level.get("doors", [])},
                                         level["surfaces"], level["tiles"], level["floor"], os.path.join(levels, name))
        json.dump(level, open(path, "w", encoding="utf-8"), separators=(",", ":"))
        n = sum(1 for t in level["things"] if t.get("panel"))
        if n:
            print(f"{name}: {n} panel things")


def model_mesh(models_raw, ranges, index):
    """Triangles of one model in model space (game units): pos, raw texel uv, color."""
    a, b = ranges[index]
    g = gx.GX()
    g.run(models_raw, a, b)
    pos, uv, col = [], [], []
    for poly in g.polys:
        v = poly.verts
        for k in range(1, len(v) - 1):
            for x, y, z, s_, t_, c in (v[0], v[k], v[k + 1]):
                pos += [round(x, 2), round(y, 2), round(z, 2)]
                uv += [round(s_, 3), round(t_, 3)]
                col += [round(c[0], 3), round(c[1], 3), round(c[2], 3)]
    return pos, uv, col


def export(data_root, name, out_root, bank=None, entities=None):
    bank = bank or textures.TextureBank(data_root)
    entities = entities if entities is not None else read_entities(data_root)
    maps = os.path.join(data_root, "maps")
    chunks = mapgeo.read_chunks(open(os.path.join(maps, name), "rb").read())
    bsp = open(os.path.join(maps, name + ".bsp"), "rb").read()
    out = os.path.join(out_root, name)
    os.makedirs(out, exist_ok=True)

    events, commands = read_scripts(bsp)
    lines = read_lines(bsp)
    surfaces = {}
    for _, polys in chunks:
        for poly in polys:
            key = mapgeo.material_key(poly)
            surf = surfaces.setdefault(key, {"pos": [], "uv": [], "col": []})
            w = h = 1.0
            if key[0] in bank.shaders:
                t = bank.texs[bank.shaders[key[0]][0].texture]
                w, h = t.alloc_w, t.alloc_h
            v = poly.verts
            for i in range(1, len(v) - 1):  # fan -> triangles
                for x, y, z, s, t, c in (v[0], v[i], v[i + 1]):
                    surf["pos"] += [round(x, 2), round(y, 2), round(z, 2)]
                    surf["uv"] += [round(s / w, 5), round(t / h, 5)]
                    surf["col"] += [round(c[0], 3), round(c[1], 3), round(c[2], 3)]

    materials, mesh = [], []
    for i, ((sid, transp), surf) in enumerate(sorted(surfaces.items(), key=lambda kv: (kv[0][0] or -1, kv[0][1]))):
        png = None
        if sid in bank.shaders:
            s = bank.shaders[sid][0]
            png = f"mat_{sid}_{int(transp)}.png"
            im = bank.image(s.texture, s.palette, transp)
            im.save(os.path.join(out, png))
            remaster.normal_map(im).save(os.path.join(out, png[:-4] + "_n.png"))
        materials.append({"shader": sid, "texture": png, "transparent": transp})
        mesh.append({"material": i, **surf})

    things = read_things(bsp)
    sprites = export_sprites(bank, {t["type"] for t in things}, out)
    composite_sprites(bank, out, sprites)
    for t in things:
        t.update(entities.get(t["type"], {}))
        t["sprite"] = sprites.get(t["type"])
    # 3D props: models.bin meshes with their shader textures (UVs normalized by the texture allocation size)
    models_raw = open(os.path.join(data_root, "textures", "models.bin"), "rb").read()
    model_ranges = textures.load_index(open(os.path.join(data_root, "shaders.bin"), "rb").read())[2]
    props, prop_meshes = {}, {}
    for tid in sorted({t["type"] for t in things if not t["sprite"]}):
        parts = []
        for model, shader, alpha in prop_parts(bank, tid):
            key = f"{model}_{shader}_{int(alpha * 100)}"
            if key not in prop_meshes and shader in bank.shaders:
                tex = bank.texs[bank.shaders[shader][0].texture]
                pos, uv, col = model_mesh(models_raw, model_ranges, model)
                uv = [round(u / (tex.alloc_w if i % 2 == 0 else tex.alloc_h), 5) for i, u in enumerate(uv)]
                # Shader 0 = untextured (potion glass): vertex colors only.
                png = f"prop_{shader}.png" if shader != 0 else None
                if png and not os.path.isfile(os.path.join(out, png)):
                    im = bank.image(bank.shaders[shader][0].texture, bank.shaders[shader][0].palette, True)
                    im.save(os.path.join(out, png))
                    remaster.normal_map(im).save(os.path.join(out, png[:-4] + "_n.png"))
                prop_meshes[key] = {"texture": png, "pos": pos, "uv": uv, "col": col, "alpha": alpha}
            if key in prop_meshes:
                parts.append(key)
        if parts:
            props[str(tid)] = parts
    for t in things:
        t["prop"] = str(t["type"]) in props
    export_panels(bank, things, out)
    export_sconces(bank, things, out)
    # Doors are not in the render geometry: the engine draws a panel on the line with shader 257 + line texture.
    door_out = []
    for i in door_lines(lines, commands):
        ln = lines[i]
        sid = DOOR_SHADER_BASE + ln["tex"]
        if sid not in bank.shaders:
            continue
        png = f"prop_door_{sid}.png"
        if not os.path.isfile(os.path.join(out, png)):
            im = bank.image(bank.shaders[sid][0].texture, bank.shaders[sid][0].palette, True)
            im.save(os.path.join(out, png))
            remaster.normal_map(im).save(os.path.join(out, png[:-4] + "_n.png"))
        mid_x, mid_y = (ln["x1"] + ln["x2"]) / 2, (ln["y1"] + ln["y2"]) / 2
        door_out.append({"line": i, "row": int(mid_y // 64), "col": int(mid_x // 64), "texture": png,
                         "x1": ln["x1"], "y1": ln["y1"], "x2": ln["x2"], "y2": ln["y2"]})
    walls_out = line_walls(bank, lines, set(door_lines(lines, commands)), mesh, read_tiles(bsp),
                           floor_heights(chunks), out)
    wand = read_map_strings(data_root, "WandChats")
    items = item_names(data_root)
    import collision  # noqa: E402 (imports this module)
    level = {"name": name, "events": events, "doors": door_out, "line_walls": walls_out, "wand_chats": wand, "item_names": items, "commands": commands, "strings": read_map_strings(data_root, name),
             "props": props, "prop_meshes": prop_meshes, "grid": GRID, "tile_size": 64, "tiles": read_tiles(bsp), "spawn": read_spawn(bsp),
             "floor": floor_heights(chunks), "things": things, "materials": materials, "surfaces": mesh,
             "move_block": collision.move_blocks(lines, read_tiles(bsp), set(door_lines(lines, commands)),
                                                 start=collision.spawn_cell(bsp), protect=collision.event_cells(events))}
    with open(os.path.join(out, "level.json"), "w") as f:
        json.dump(level, f, separators=(",", ":"))
    tris = sum(len(s["pos"]) // 9 for s in mesh)
    print(f"{name}: {tris} triangles, {len(materials)} materials, {len(things)} things "
          f"({sum(1 for t in things if t['sprite'])} sprites, {sum(1 for t in things if t['prop'])} props) -> {out}")


def add_sconces(data_root, level_dir):
    """Adds the wall niches to an already exported level."""
    bank = textures.TextureBank(data_root)
    path = os.path.join(level_dir, "level.json")
    level = json.load(open(path, encoding="utf-8"))
    export_sconces(bank, level["things"], level_dir)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(level, f, separators=(",", ":"))


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "--sconces":
        add_sconces(sys.argv[2], sys.argv[3])
        return
    if len(sys.argv) == 4 and sys.argv[1] == "--composites":
        recomposite(sys.argv[2], sys.argv[3])
        return
    if len(sys.argv) == 4 and sys.argv[1] == "--panels":
        add_panels(sys.argv[2], sys.argv[3])
        return
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    root, name, out = sys.argv[1:]
    bank = textures.TextureBank(root)
    entities = read_entities(root)
    if name == "all":
        names = sorted(f for f in os.listdir(os.path.join(root, "maps")) if "." not in f)
    else:
        names = [name]
    for n in names:
        export(root, n, out, bank, entities)


if __name__ == "__main__":
    main()
