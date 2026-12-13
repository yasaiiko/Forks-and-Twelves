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
import textures  # noqa: E402

GRID = 32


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


def export(data_root, name, out_root, bank=None):
    bank = bank or textures.TextureBank(data_root)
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
            bank.image(s.texture, s.palette, transp).save(os.path.join(out, png))
        materials.append({"shader": sid, "texture": png, "transparent": transp})
        mesh.append({"material": i, **surf})

    level = {"name": name, "grid": GRID, "tile_size": 64, "tiles": read_tiles(bsp),
             "things": read_things(bsp), "materials": materials, "surfaces": mesh}
    with open(os.path.join(out, "level.json"), "w") as f:
        json.dump(level, f, separators=(",", ":"))
    tris = sum(len(s["pos"]) // 9 for s in mesh)
    print(f"{name}: {tris} triangles, {len(materials)} materials -> {out}")


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    root, name, out = sys.argv[1:]
    bank = textures.TextureBank(root)
    if name == "all":
        names = sorted(f for f in os.listdir(os.path.join(root, "maps")) if "." not in f)
    else:
        names = [name]
    for n in names:
        export(root, n, out, bank)


if __name__ == "__main__":
    main()
