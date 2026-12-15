"""Gaya, the dragon of the hub, as a solid 3D model with a painted skin.

Inputs in gamedata/gaya3d (your own art; nothing of it is in the repository):
  gaya.ply                   the mesh, about 100k triangles, y up, facing +z (made from a painted reference with TripoSG)
  paint_front/side/rear.jpg  the model painted over clay renders from the cameras of VIEWS, on white
  paint_head.jpg, paint_head_side.jpg, headcams.json   optional: portraits of head and neck, with their cameras
  concept.jpg, cams.json     optional: the reference itself and the camera fitted to it
  *_x4.png                   optional: the same pictures upscaled

The skin is unwrapped (xatlas), each texel takes its colour from the pictures that see it best, what no picture sees
comes from the mirrored side of the body, the rest from its nearest neighbour. Writes gamedata/models/gaya.bin,
gaya.png (alpha = glow of the eyes, inverted) and gaya_n.png.

gaya.bin, little-endian: u32 vertices, u32 indices, then float32 position[3], normal[3], uv[2], weight[4] arrays
(weights: r neck and head, g wings, b chest, a unused), then u32 indices. Units: 1 = her height, feet on y = 0,
claws at z = 0 and facing +z, x centred.

Usage: python tools/gaya_model.py [gamedata] [texture size]      (needs numpy, scipy, pillow, xatlas)
"""
import json
import math
import os
import struct
import sys

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.spatial import cKDTree

VIEWS = {"front": (0, 6), "side": (90, 12), "rear": (180, 28)}  # yaw, pitch in degrees
FOCAL, DISTANCE = 1.82, 3.95
TRUST = {"front": 1.0, "side": 0.8, "rear": 0.9, "concept": 0.75, "head": 2.2, "head_side": 1.9}
DEPTH = 0.8        # her length is foreshortened a little to fit the cave
# Her neck reaches out over whoever stands before her: how far it bends forward (radians) at each height. The head
# moves as one rigid piece at its end, HEAD_TURN further down than it was made and HEAD_SIZE larger.
REACH = [(0.0, 0.0), (0.42, 0.0), (0.55, 0.65), (0.66, 0.92), (1.4, 0.92)]
HEAD_TURN = 0.28
HEAD_SIZE = 1.4
HEAD_AT = (0.50, 0.36)      # y, z of the nape in the mesh, and the direction in which the head lies beyond it
HEAD_BEYOND = (0.6, 0.8)
EYES = {"head": [(0.414, 0.664), (0.586, 0.664)], "head_side": [(0.633, 0.613)]}  # where the portraits show them


def head_part(p):
    """Head and neck: what the portraits were painted from."""
    return (np.abs(p[:, 0]) < 0.19) & (p[:, 1] > 0.1) & (p[:, 2] > 0.12)


def load_ply(path):
    head, body = open(path, "rb").read().split(b"end_header\n", 1)
    head = head.decode()
    nv = int(head.split("element vertex ")[1].split()[0])
    nf = int(head.split("element face ")[1].split()[0])
    kinds = {"float": "<f4", "double": "<f8", "uchar": "u1", "int": "<i4"}
    props = [ln.split()[1:] for ln in head.split("element vertex")[1].split("element face")[0].splitlines()
             if ln.startswith("property")]
    v = np.frombuffer(body, np.dtype([(n, kinds[t]) for t, n in props]), nv)
    f = np.frombuffer(body, np.dtype([("n", "u1"), ("i", "<i4", 3)]), nf, nv * v.dtype.itemsize)["i"]
    return np.stack([v["x"], v["y"], v["z"]], -1).astype(np.float64), f.astype(np.int64)


def vertex_normals(v, f):
    n = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]])
    out = np.zeros_like(v)
    for i in range(3):
        np.add.at(out, f[:, i], n)
    return out / (np.linalg.norm(out, axis=1, keepdims=True) + 1e-12)


def foreground(rgb):
    white = rgb.min(2) > 238
    lab, n = ndimage.label(white)
    sizes = ndimage.sum(white, lab, range(1, n + 1))
    bg = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 60])
    fg = ndimage.binary_erosion(~bg, iterations=2)
    lab, n = ndimage.label(fg)
    sizes = ndimage.sum(fg, lab, range(1, n + 1))
    return lab == np.argmax(sizes) + 1


class Camera:
    def __init__(self, params):
        yaw, pitch, roll, self.dist, self.focal, self.sx, self.sy = params
        cy, sy, cp, sp, cr, sr = (g(a) for a in (yaw, pitch, roll) for g in (math.cos, math.sin))
        self.rot = (np.array([[cr, -sr, 0], [sr, cr, 0], [0, 0, 1]]) @ np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]])
                    @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]))

    def project(self, p):
        q = p @ self.rot.T
        z = self.dist - q[:, 2]
        return np.stack([0.5 + self.sx + self.focal * q[:, 0] / z, 0.5 + self.sy - self.focal * q[:, 1] / z], -1), z

    def facing(self, p, n):
        q = p @ self.rot.T
        ray = np.array([0, 0, self.dist]) - q
        return np.einsum("ij,ij->i", n @ self.rot.T, ray / np.linalg.norm(ray, axis=1, keepdims=True))


class Picture:
    """A painting with its camera, the depth of the mesh seen from it, and a warp that lays the mesh's outline on
    the painted one."""

    def __init__(self, src, name, cam, pts, part=None):
        self.name, self.cam, self.part = name, cam, part
        if part is not None:
            pts = pts[part(pts)]
        im = Image.open(os.path.join(src, name + ".jpg")).convert("RGB")
        small = np.asarray(im.resize((1024, 1024), Image.LANCZOS)).astype(np.float32)
        self.fg = foreground(small)
        big = os.path.join(src, name + "_x4.png")
        self.img = np.asarray((Image.open(big) if os.path.exists(big) else im).convert("RGB").resize((2048, 2048), Image.LANCZOS)).astype(np.float32)
        # Colours spread past the outline, so a sample near the edge never takes the white paper.
        fg2 = np.asarray(Image.fromarray(ndimage.binary_erosion(self.fg, iterations=2)).resize((2048, 2048)))
        idx = ndimage.distance_transform_edt(~fg2, return_distances=False, return_indices=True)
        self.img = self.img[idx[0], idx[1]]
        size = 1024
        uv, z = cam.project(pts)
        i = (uv * size).astype(int)
        ok = ((i >= 0) & (i < size)).all(1)
        zb = np.full(size * size, 99.0)
        np.minimum.at(zb, i[ok, 1] * size + i[ok, 0], z[ok])
        zb = zb.reshape(size, size)
        seen = ndimage.binary_closing(zb < 90, iterations=2)
        zb = np.where(zb < 90, zb, ndimage.minimum_filter(zb, 3))
        self.zb = zb
        self.jump = ndimage.maximum_filter(np.where(zb < 90, zb, 9), 5) - ndimage.minimum_filter(zb, 5) > 0.12
        print("%s: outline overlap %.3f" % (name, (seen & self.fg).sum() / (seen | self.fg).sum()))
        fits = (seen & self.fg).sum() > 0.8 * (seen | self.fg).sum()
        self.warp = self._warp(seen) if fits else np.zeros((2, 128, 128), np.float32)

    def _warp(self, seen):
        rim_m = np.argwhere(seen & ~ndimage.binary_erosion(seen))[::3].astype(np.float32)
        rim_p = np.argwhere(self.fg & ~ndimage.binary_erosion(self.fg, iterations=1)).astype(np.float32)
        d, j = cKDTree(rim_p).query(rim_m)
        good = d < 22
        move = np.zeros((2, 128, 128), np.float32)
        weight = np.zeros((128, 128), np.float32) + 1e-3
        cell = (rim_m[good] / 8).astype(int)
        delta = rim_p[j[good]] - rim_m[good]
        np.add.at(weight, (cell[:, 0], cell[:, 1]), 1)
        for k in range(2):
            np.add.at(move[k], (cell[:, 0], cell[:, 1]), delta[:, k])
        w = ndimage.gaussian_filter(weight, 2.2)
        return np.stack([ndimage.gaussian_filter(move[k], 2.2) / w for k in range(2)]) / 1024.0

    def sample(self, p, n):
        uv, z = self.cam.project(p)
        px = np.clip(uv * 1024, 0, 1023)
        c = [px[:, 1], px[:, 0]]
        depth = ndimage.map_coordinates(self.zb, c, order=0)
        face = self.cam.facing(p, n)
        inside = ((uv > 0.003) & (uv < 0.997)).all(1)
        ok = inside & (z < depth + 0.03) & (face > 0.12)
        if self.part is not None:
            ok &= self.part(p)
        soft = 1.0 - 0.85 * ndimage.map_coordinates(self.jump.astype(np.float32), c, order=1)
        g = [np.clip(uv[:, 1] * 128 - 0.5, 0, 127), np.clip(uv[:, 0] * 128 - 0.5, 0, 127)]
        dy, dx = (ndimage.map_coordinates(w, g, order=1) for w in self.warp)
        s = [np.clip((uv[:, 1] + dy) * 2048 - 0.5, 0, 2047), np.clip((uv[:, 0] + dx) * 2048 - 0.5, 0, 2047)]
        col = np.stack([ndimage.map_coordinates(self.img[..., k], s, order=1) for k in range(3)], -1)
        return col, np.where(ok, np.clip(face, 0, 1) ** 2 * soft, 0.0)


def raster_atlas(uv, faces, size):
    """Triangle and barycentric weights of every texel."""
    tri = np.full((size, size), -1, np.int32)
    bary = np.zeros((size, size, 3), np.float32)
    t = uv[faces] * size - 0.5
    lo = np.maximum(np.floor(t.min(1)).astype(int), 0)
    hi = np.minimum(np.ceil(t.max(1)).astype(int), size - 1)
    for k in range(len(faces)):
        (x0, y0), (x1, y1), (x2, y2) = t[k]
        det = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(det) < 1e-12:
            continue
        ys, xs = np.mgrid[lo[k, 1]:hi[k, 1] + 1, lo[k, 0]:hi[k, 0] + 1]
        a = ((y1 - y2) * (xs - x2) + (x2 - x1) * (ys - y2)) / det
        b = ((y2 - y0) * (xs - x2) + (x0 - x2) * (ys - y2)) / det
        c = 1 - a - b
        m = (a > -0.02) & (b > -0.02) & (c > -0.02)
        tri[ys[m], xs[m]] = k
        bary[ys[m], xs[m]] = np.stack([a[m], b[m], c[m]], -1)
    return tri, np.clip(bary, 0, 1)


def main() -> None:
    root = sys.argv[1] if len(sys.argv) > 1 else "gamedata"
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 4096
    import xatlas
    src, out = os.path.join(root, "gaya3d"), os.path.join(root, "models")
    os.makedirs(out, exist_ok=True)
    v, f = load_ply(os.path.join(src, "gaya.ply"))
    n = vertex_normals(v, f)
    if np.einsum("ij,ij->i", n, v - v.mean(0)).mean() < 0:
        f, n = f[:, ::-1].copy(), -n

    cache = os.path.join(src, "atlas.npz")
    if os.path.exists(cache) and os.path.getmtime(cache) > os.path.getmtime(os.path.join(src, "gaya.ply")):
        a = np.load(cache)
        vmap, faces, uv = a["vmap"], a["faces"], a["uv"]
    else:
        atlas = xatlas.Atlas()
        atlas.add_mesh(v.astype(np.float32), f.astype(np.uint32), n.astype(np.float32))
        chart, pack = xatlas.ChartOptions(), xatlas.PackOptions()
        chart.max_cost = 6.0  # fewer, larger pieces of skin
        pack.resolution, pack.padding = 2048, 3
        atlas.generate(chart, pack)
        vmap, faces, uv = atlas[0]
        np.savez(cache, vmap=vmap, faces=faces, uv=uv)
    vmap, faces, uv = vmap.astype(np.int64), faces.astype(np.int64), uv.astype(np.float64)
    print("atlas: %d vertices, %d triangles" % (len(vmap), len(faces)))
    pos, nor = v[vmap], n[vmap]

    rng = np.random.default_rng(0)
    r = rng.dirichlet((1, 1, 1), (len(f), 24))
    pts = np.concatenate([v, np.einsum("fkc,fcd->fkd", r, v[f]).reshape(-1, 3)])
    pictures = [Picture(src, "paint_" + k, Camera([math.radians(y), math.radians(p), 0, DISTANCE, FOCAL, 0, 0]), pts)
                for k, (y, p) in VIEWS.items() if os.path.exists(os.path.join(src, "paint_%s.jpg" % k))]
    if os.path.exists(os.path.join(src, "headcams.json")):
        for k, params in json.load(open(os.path.join(src, "headcams.json"))).items():
            if os.path.exists(os.path.join(src, "paint_%s.jpg" % k)):
                pictures.append(Picture(src, "paint_" + k, Camera(params), pts, head_part))
    if os.path.exists(os.path.join(src, "cams.json")):
        pictures.append(Picture(src, "concept", Camera(json.load(open(os.path.join(src, "cams.json")))["concept"]), pts))

    tri, bary = raster_atlas(uv, faces, size)
    used = np.argwhere(tri >= 0)
    t, b = tri[used[:, 0], used[:, 1]], bary[used[:, 0], used[:, 1]]
    p = np.einsum("ic,icd->id", b, pos[faces[t]])
    q = np.einsum("ic,icd->id", b, nor[faces[t]])
    q /= np.linalg.norm(q, axis=1, keepdims=True) + 1e-9
    print("texels %d" % len(p))
    total, weight = np.zeros((len(p), 3)), np.zeros(len(p))
    flip = np.array([-1.0, 1, 1])
    twin = cKDTree(pts[::4]).query(p * flip, distance_upper_bound=0.03, workers=-1)[0] < 0.02  # symmetric parts only
    for mirrored in (False, True):
        for pic in pictures:
            col, w = pic.sample(p * flip if mirrored else p, q * flip if mirrored else q)
            # Sharp choice: the best view wins, its neighbours only soften the border.
            w = (w * TRUST[pic.name.replace("paint_", "")]) ** 5
            if mirrored:
                w = np.where(twin, w * 1e-4, 0.0)
            total += col * w[:, None]
            weight += w
    seen = weight > 1e-9
    print("painted directly or mirrored: %.1f%%" % (100 * seen.mean()))
    colour = total / np.maximum(weight, 1e-12)[:, None]
    some = np.flatnonzero(seen)[::3]
    tree = cKDTree(np.concatenate([p[some], q[some] * 0.08], 1))
    lost = np.flatnonzero(~seen)
    _, near = tree.query(np.concatenate([p[lost], q[lost] * 0.08], 1), k=6, workers=-1)
    colour[lost] = colour[some[near]].mean(1) * 0.8

    # Eyes: the amber of the portraits, on both sides of the face.
    glow = np.zeros(len(p))
    for pic in pictures:
        for ex, ey in EYES.get(pic.name.replace("paint_", ""), []):
            for side in (np.ones(3), flip):
                puv, _ = pic.cam.project(p * side)
                d = np.hypot(puv[:, 0] - ex, puv[:, 1] - ey)
                close = np.flatnonzero(d < 0.022)
                col, w = pic.sample(p[close] * side, q[close] * side)
                amber = np.clip((col[:, 0] - 150) / 60, 0, 1) * np.clip((col[:, 1] - 80) / 50, 0, 1) * np.clip((col[:, 0] - col[:, 2] - 95) / 60, 0, 1)
                glow[close] = np.maximum(glow[close], amber * (w > 0) * np.clip(2 - d[close] / 0.011, 0, 1))
    print("glowing texels %d" % (glow > 0.3).sum())

    tex = np.zeros((size, size, 3), np.float32)
    tex[used[:, 0], used[:, 1]] = colour
    shine = np.zeros((size, size), np.float32)
    shine[used[:, 0], used[:, 1]] = glow
    idx = ndimage.distance_transform_edt(tri < 0, return_distances=False, return_indices=True)
    tex, shine = tex[idx[0], idx[1]], shine[idx[0], idx[1]]
    rgba = np.dstack([np.clip(tex * 0.92, 0, 255), 255 * (1 - shine)]).astype(np.uint8)
    Image.fromarray(rgba, "RGBA").save(os.path.join(out, "gaya.png"))
    lum = tex.mean(2) / 255.0
    relief = ndimage.gaussian_filter(lum - ndimage.gaussian_filter(lum, size / 170), size / 4096)
    k = 2.4 * size / 2048
    nx, ny = -ndimage.sobel(relief, 1) * k, ndimage.sobel(relief, 0) * k
    nrm = np.stack([nx, ny, np.ones_like(nx)], -1)
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8)).resize((size // 2, size // 2), Image.BOX).save(os.path.join(out, "gaya_n.png"))

    # Animation weights and the final pose.
    floor = np.percentile(v[:, 1], 0.3)
    tall = v[:, 1].max() - floor
    x, y, z = pos[:, 0] / tall, (pos[:, 1] - floor) / tall, pos[:, 2] / tall
    smooth = lambda a, b, s: np.clip((s - a) / (b - a), 0, 1) ** 2 * (3 - 2 * np.clip((s - a) / (b - a), 0, 1))
    wing = smooth(0.2, 0.6, np.abs(x)) * (y > 0.34) * (z < 0.25)
    neck = smooth(0.45, 0.8, y) * (np.abs(x) < 0.2)
    chest = np.exp(-((x / 0.2) ** 2 + ((y - 0.36) / 0.18) ** 2 + ((z - 0.25) / 0.25) ** 2))
    z = (z - z.max()) * DEPTH
    axis = -0.42  # depth of the neck's root
    share = (1.0 - smooth(0.17, 0.3, np.abs(x))) * smooth(-0.75, -0.6, z)  # neck and head only
    s = np.linspace(0, 1.4, 700)
    angle = ndimage.gaussian_filter1d(np.interp(s, *zip(*REACH)), 14)
    spine_y = np.concatenate([[0], np.cumsum(np.cos(angle[:-1]) * np.diff(s))])
    spine_z = np.concatenate([[0], np.cumsum(np.sin(angle[:-1]) * np.diff(s))])

    def bend(yy, zz, part):
        an = np.interp(yy, s, angle) * part
        return (yy + (np.interp(yy, s, spine_y) - yy) * part - (zz - axis) * np.sin(an),
                axis + np.interp(yy, s, spine_z) * part + (zz - axis) * np.cos(an))

    ny2, nz2 = bend(np.clip(y, 0, 1.39), z, share)
    front = (pos[:, 2] / tall).max()
    nape = np.array([(HEAD_AT[0] - floor) / tall, (HEAD_AT[1] / tall - front) * DEPTH])
    nape_y, nape_z = bend(nape[0], nape[1], 1.0)
    beyond = (pos[:, 1] - HEAD_AT[0]) * HEAD_BEYOND[0] + (pos[:, 2] - HEAD_AT[1]) * HEAD_BEYOND[1]
    head = smooth(-0.07, 0.02, beyond) * (np.abs(pos[:, 0]) < 0.19) * (pos[:, 1] > 0.1)
    ct, st = math.cos(HEAD_TURN), math.sin(HEAD_TURN)
    dy, dz = (y - nape[0]) * HEAD_SIZE, (z - nape[1]) / DEPTH * HEAD_SIZE  # her face keeps its true proportions
    hy, hz = nape_y + dy * ct - dz * st, nape_z + dy * st + dz * ct
    ny2, nz2 = ny2 + (hy - ny2) * head, nz2 + (hz - nz2) * head
    x = x * (1.0 + (HEAD_SIZE - 1.0) * head)
    neck = np.maximum(neck, head)
    final = np.stack([x, np.where(y < 0, y, ny2), nz2], -1)
    fn = vertex_normals(final, faces)
    # Normals shared across the cuts of the skin.
    key = np.zeros_like(v)
    np.add.at(key, vmap, fn)
    key /= np.linalg.norm(key, axis=1, keepdims=True) + 1e-12
    fn = key[vmap]
    print("size %s" % np.ptp(final, 0).round(2))
    with open(os.path.join(out, "gaya.bin"), "wb") as fh:
        fh.write(struct.pack("<II", len(final), faces.size))
        for arr in (final, fn, uv, np.stack([neck, wing, chest, np.zeros(len(x))], -1)):
            fh.write(arr.astype("<f4").tobytes())
        fh.write(faces.astype("<u4").tobytes())


if __name__ == "__main__":
    main()
