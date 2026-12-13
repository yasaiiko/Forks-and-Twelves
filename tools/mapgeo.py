"""Map render geometry (the decompressed maps/map_X file).

The file is a sequence of chunks (roughly one per BSP leaf):

    u32 header_size              = 12 + 12 * n
    u32 list_size                bytes of GX display list
    u32 n                        number of material bindings
    n * { u32 teximage_off,      offset (inside the list) of the TEXIMAGE_PARAM argument patched at load time
          u32 pltt_off,          offset of the PLTT_BASE argument patched at load time
          u32 shader_id }        material (see textures.load_shaders)
    u8  list[list_size]          packed GX commands

Usage:  python tools/mapgeo.py <map_X> <out.obj> [gamedata/data]
With the data folder, also writes one PNG per material and a textured .mtl.
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gx  # noqa: E402

TEX_COLOR0_TRANSPARENT = 1 << 29


def read_chunks(data: bytes):
    """Returns a list of (bindings, polys); every poly gets .shader set."""
    p, out = 0, []
    while p < len(data):
        hs, ls, n = struct.unpack_from("<3I", data, p)
        if hs != 12 + 12 * n:
            raise ValueError(f"bad chunk at 0x{p:x}")
        binds = [struct.unpack_from("<3I", data, p + 12 + 12 * i) for i in range(n)]
        start, end = p + hs, p + hs + ls
        g, q, cur = gx.GX(), start, None
        # The active material changes once the list passes each patched TEXIMAGE_PARAM argument.
        for off, sid in sorted((t, sid) for t, _, sid in binds) + [(ls, None)]:
            before = len(g.polys)
            while q < start + off:
                nq = g.run_one(data, q, end)
                if nq is None:
                    break
                q = nq
            for poly in g.polys[before:]:
                poly.shader = cur
            cur = sid
        out.append((binds, g.polys))
        p = end
    return out


def material_key(poly):
    return (poly.shader, bool(poly.tex & TEX_COLOR0_TRANSPARENT))


def write_obj(chunks, path, data_root=None):
    """OBJ in game units (one tile = 64), Y up. One material per (shader, color-0 transparency)."""
    base = os.path.splitext(path)[0]
    name = os.path.basename(base)
    sizes, used = {}, set()
    bank = None
    if data_root:
        import textures
        bank = textures.TextureBank(data_root)
    with open(path, "w") as f:
        f.write(f"mtllib {name}.mtl\n")
        vi, last = 1, None
        for _, polys in chunks:
            for poly in polys:
                key = material_key(poly)
                if key != last:
                    f.write(f"usemtl m{key[0]}_{int(key[1])}\n")
                    last = key
                    used.add(key)
                w, h = 1.0, 1.0
                if bank and key[0] in bank.shaders:
                    t = bank.texs[bank.shaders[key[0]][0].texture]
                    w, h = t.alloc_w, t.alloc_h
                for x, y, z, s, t, _ in poly.verts:
                    # game: X east, Y south, Z up  ->  OBJ: X, Z (up), Y
                    f.write(f"v {x:.3f} {z:.3f} {y:.3f}\nvt {s / w:.5f} {t / h:.5f}\n")
                f.write("f " + " ".join(f"{vi + k}/{vi + k}" for k in range(len(poly.verts))) + "\n")
                vi += len(poly.verts)
    tex_dir = base + "_tex"
    with open(base + ".mtl", "w") as f:
        for sid, transp in sorted(used, key=lambda k: (-1 if k[0] is None else k[0], k[1])):
            f.write(f"newmtl m{sid}_{int(transp)}\nKd 1 1 1\n")
            if bank and sid in bank.shaders:
                s = bank.shaders[sid][0]
                os.makedirs(tex_dir, exist_ok=True)
                png = f"m{sid}_{int(transp)}.png"
                bank.image(s.texture, s.palette, transp).save(os.path.join(tex_dir, png))
                f.write(f"map_Kd {os.path.basename(tex_dir)}/{png}\n")
            f.write("\n")


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    chunks = read_chunks(open(sys.argv[1], "rb").read())
    write_obj(chunks, sys.argv[2], sys.argv[3] if len(sys.argv) == 4 else None)
    n = sum(len(p) for _, p in chunks)
    print(f"{len(chunks)} chunks, {n} polygons -> {sys.argv[2]}")


if __name__ == "__main__":
    main()
