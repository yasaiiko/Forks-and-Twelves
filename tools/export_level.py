"""Converts one level into the runtime format loaded by the Godot engine.

Usage:  python tools/export_level.py <gamedata/data> <map_name> <out_dir>
        python tools/export_level.py gamedata/data all gamedata/levels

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
import mapgeo  # noqa: E402
import remaster  # noqa: E402
import textures  # noqa: E402

GRID = 32
# BSP header facing byte -> engine facing (0 north, 1 east, 2 south, 3 west); inferred from all 13 levels.
FACING = {0: 3, 1: 1, 2: 0, 3: 2}
ENTITY_TYPES = {2: "monster", 3: "npc", 4: "seal", 6: "item", 7: "decoration", 8: "hazard", 9: "monster_stats",
                10: "breakable", 11: "food"}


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
    p = 0x19
    n = struct.unpack_from("<H", bsp, p)[0]
    p += 2 + n * 10
    n = struct.unpack_from("<H", bsp, p)[0]
    p += 2 + n * 10
    n = struct.unpack_from("<H", bsp, p)[0]
    p += 2
    out = []
    for i in range(n):
        tag, x, y, kind, flags = struct.unpack_from("<HBBBB", bsp, p + 6 * i)
        out.append({"tag": tag, "x": x * 8, "y": y * 8, "type": kind, "flags": flags})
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


def export(data_root, name, out_root, bank=None, entities=None):
    bank = bank or textures.TextureBank(data_root)
    entities = entities if entities is not None else read_entities(data_root)
    maps = os.path.join(data_root, "maps")
    chunks = mapgeo.read_chunks(open(os.path.join(maps, name), "rb").read())
    bsp = open(os.path.join(maps, name + ".bsp"), "rb").read()
    out = os.path.join(out_root, name)
    os.makedirs(out, exist_ok=True)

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
    for t in things:
        t.update(entities.get(t["type"], {}))
        t["sprite"] = sprites.get(t["type"])
    level = {"name": name, "grid": GRID, "tile_size": 64, "tiles": read_tiles(bsp), "spawn": read_spawn(bsp),
             "floor": floor_heights(chunks), "things": things, "materials": materials, "surfaces": mesh}
    with open(os.path.join(out, "level.json"), "w") as f:
        json.dump(level, f, separators=(",", ":"))
    tris = sum(len(s["pos"]) // 9 for s in mesh)
    print(f"{name}: {tris} triangles, {len(materials)} materials, {len(things)} things "
          f"({sum(1 for t in things if t['sprite'])} sprites) -> {out}")


def main():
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
