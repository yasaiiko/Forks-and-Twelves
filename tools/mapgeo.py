"""Lectura de la geometría de render de un mapa (archivo maps/map_X descomprimido).

El archivo es una secuencia de bloques (uno por hoja del BSP, aprox.):

    u32 header_size              = 12 + 12 * n
    u32 list_size                bytes de display list GX
    u32 n                        número de enlaces de material
    n * { u32 teximage_off,      offset (dentro de la lista) del parámetro de TEXIMAGE_PARAM a parchear
          u32 pltt_off,          offset del parámetro de PLTT_BASE a parchear
          u32 shader_id }        material (índice en shaders.bin)
    u8  list[list_size]          comandos GX empaquetados

Uso como script:  python tools/mapgeo.py <map_X> <salida.obj>
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gx  # noqa: E402


def read_chunks(data: bytes):
    """Devuelve una lista de (bindings, polys) por bloque; cada poly lleva .shader."""
    p, out = 0, []
    while p < len(data):
        hs, ls, n = struct.unpack_from("<3I", data, p)
        if hs != 12 + 12 * n:
            raise ValueError(f"bloque inválido en 0x{p:x}")
        binds = [struct.unpack_from("<3I", data, p + 12 + 12 * i) for i in range(n)]
        g = gx.GX()
        # El shader activo cambia cuando la lista alcanza cada offset de TEXIMAGE parcheado.
        marks = sorted((t, sid) for t, _, sid in binds)
        list_start = p + hs
        polys = []
        cur = None
        q = list_start
        end = list_start + ls
        for off, sid in marks + [(ls, None)]:
            stop = list_start + off
            if stop > q:
                before = len(g.polys)
                q = _run_until(g, data, q, stop, end)
                for poly in g.polys[before:]:
                    poly.shader = cur
            cur = sid
        before = len(g.polys)
        g.run(data, q, end)
        for poly in g.polys[before:]:
            poly.shader = cur
        polys = g.polys
        out.append((binds, polys))
        p += hs + ls
    return out


def _run_until(g, data, q, stop, end):
    """Ejecuta palabras de comando completas hasta pasar `stop` (el parámetro parcheado)."""
    while q < stop:
        nq = g.run_one(data, q, end)
        if nq is None:
            break
        q = nq
    return q


def write_obj(chunks, path):
    """OBJ en unidades del juego (1 casilla = 64), Y arriba. Un material por shader."""
    mtl = os.path.splitext(os.path.basename(path))[0] + ".mtl"
    shaders = set()
    with open(path, "w") as f:
        f.write(f"mtllib {mtl}\n")
        vi = 1
        last = object()
        for _, polys in chunks:
            for poly in polys:
                if poly.shader != last:
                    f.write(f"usemtl shader_{poly.shader}\n")
                    last = poly.shader
                    shaders.add(poly.shader)
                for x, y, z, s, t, _ in poly.verts:
                    # juego: X este, Y sur, Z arriba  ->  OBJ: X, Z (arriba), Y
                    f.write(f"v {x:.3f} {z:.3f} {y:.3f}\nvt {s:.4f} {-t:.4f}\n")
                idx = " ".join(f"{vi + k}/{vi + k}" for k in range(len(poly.verts)))
                f.write(f"f {idx}\n")
                vi += len(poly.verts)
    with open(os.path.join(os.path.dirname(path) or ".", mtl), "w") as f:
        for sid in sorted(shaders, key=lambda v: -1 if v is None else v):
            f.write(f"newmtl shader_{sid}\nKd 0.8 0.8 0.8\n\n")


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    chunks = read_chunks(open(sys.argv[1], "rb").read())
    write_obj(chunks, sys.argv[2])
    n = sum(len(p) for _, p in chunks)
    print(f"{len(chunks)} bloques, {n} polígonos -> {sys.argv[2]}")


if __name__ == "__main__":
    main()
