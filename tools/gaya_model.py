"""Gaya, the dragon of the hub, as a 3D model: a painted reference (gamedata/gaya3d/concept.jpg, on white) and its
depth map (concept_depth.npy, 1 = near, from Depth Anything V2) become a closed mesh with separate layers (head, wings,
tail), animation weights and a normal map. Writes gamedata/models/gaya.bin, gaya.png and gaya_n.png.

gaya.bin, little-endian: u32 vertices, u32 indices, then float32 position[3], normal[3], uv[2], weight[4] arrays
(weights: r neck and head, g wings, b chest, a unused), then u32 indices. Units: 1 = her height,
feet on y = 0, facing +z, x centred.

Usage: python tools/gaya_model.py [gamedata]
"""
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

STEP = 5            # pixels per mesh cell
NEAR, FAR = 2.3, 3.5  # camera distance of depth 1 and of depth 0.35, in picture widths
DEPTH = 0.33        # her length is foreshortened to fit the cave; from the front it does not show
LEAN = 0.85         # radians: how far neck and head bend down over whoever stands before her
LEAN_FROM = 0.34    # height where the bend starts
CUT = 0.055         # a depth jump larger than this separates two layers
# Outlines on a 700 px picture: the two wings, the neck's root and tip, and points on the ground.
WINGS = [[(60, 130), (95, 118), (150, 170), (165, 260), (215, 320), (195, 385), (130, 400), (60, 450), (25, 320)],
         [(360, 95), (420, 100), (600, 180), (700, 440), (655, 440), (520, 400), (410, 415), (330, 385), (400, 290), (410, 190)]]
NECK_ROOT, NECK_TIP = 335, 190
NECK_X = (135, 345)
GROUND = [(90, 592), (222, 612), (488, 548), (395, 625), (655, 560)]


def mask_of(polys, size):
    m = Image.new("L", (700, 700), 0)
    for p in polys:
        ImageDraw.Draw(m).polygon(p, fill=255)
    return np.asarray(m.resize((size, size), Image.BILINEAR)) / 255.0


def foreground(rgb):
    white = rgb.min(2) > 238
    lab, n = ndimage.label(white)
    sizes = ndimage.sum(white, lab, range(1, n + 1))
    bg = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > 60])
    fg = ndimage.binary_erosion(~bg, iterations=2)
    lab, n = ndimage.label(fg)
    sizes = ndimage.sum(fg, lab, range(1, n + 1))
    return lab == np.argmax(sizes) + 1


def sharpen(depth, fg):
    """Depth maps blur across outlines: values near a jump (or the outline) are taken from the nearest calm pixel."""
    g = np.hypot(ndimage.sobel(depth, 0), ndimage.sobel(depth, 1)) / 8
    calm = ndimage.binary_erosion(fg, iterations=5) & (g < 0.006)
    thin = fg & (ndimage.distance_transform_edt(~calm) > 14)  # claws and horn tips have no calm core
    calm |= thin & ndimage.binary_erosion(fg, iterations=2)
    idx = ndimage.distance_transform_edt(~calm, return_distances=False, return_indices=True)
    d = depth[idx[0], idx[1]]
    return ndimage.median_filter(d, 7)


def main() -> None:
    root = sys.argv[1] if len(sys.argv) > 1 else "gamedata"
    src = os.path.join(root, "gaya3d")
    out = os.path.join(root, "models")
    os.makedirs(out, exist_ok=True)
    im = Image.open(os.path.join(src, "concept.jpg")).convert("RGB")
    size = im.width
    rgb = np.asarray(im).astype(np.float32)
    fg = foreground(rgb)
    depth = sharpen(np.load(os.path.join(src, "concept_depth.npy")), fg)
    inv = 1 / NEAR + (depth - 1) * (1 / NEAR - 1 / FAR) / 0.65
    dist = 1 / np.clip(inv, 1 / 4.5, None)
    k = size / 700.0
    wings = np.maximum(mask_of([WINGS[0]], size), mask_of([WINGS[1]], size))
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32)
    width = float(np.ptp(np.where(fg)[1]))

    def unproject(px, py, z):
        return np.stack([(px - size / 2) / width * z / 2.7, -(py - size / 2) / width * z / 2.7, -z], -1)

    # Level the ground: the plane through the feet and the tail becomes y = 0.
    feet = []
    for gx, gy in GROUND:
        x, y = int(gx * k), int(gy * k)
        near = np.argwhere(fg[y - 14:y + 15, x - 14:x + 15]) + [y - 14, x - 14]
        r, c = near[np.argmin(np.hypot(near[:, 0] - y, near[:, 1] - x))]
        feet.append(unproject(c, r, dist[r, c]))
    feet = np.array(feet)
    centre = feet.mean(0)
    up = np.linalg.svd(feet - centre)[2][2]
    up *= np.sign(up[1])
    fwd = np.array([0, 0, 1.0]) - up[2] * up
    fwd /= np.linalg.norm(fwd)
    rot = np.stack([np.cross(up, fwd), up, fwd])
    print("ground tilt %.1f deg" % np.degrees(np.arccos(up[1])))

    # Vertices on a regular grid; a cell is kept where its corners belong to one layer.
    gy, gx = np.mgrid[0:size - 1:STEP, 0:size - 1:STEP]
    # One cell past the outline: the picture's alpha trims it to the exact edge.
    inside = ndimage.binary_dilation(fg, iterations=STEP + 1)[gy, gx]
    z = dist[gy, gx]
    calm_z = ndimage.gaussian_filter(np.where(inside, z, 0), 0.8) / np.maximum(
        ndimage.gaussian_filter(inside.astype(np.float32), 0.8), 1e-3)
    z = np.where(np.abs(calm_z - z) < CUT * 0.5, calm_z, z)
    front = (unproject(gx.astype(np.float32), gy.astype(np.float32), z) - centre) @ rot.T
    corners = np.stack([z[:-1, :-1], z[:-1, 1:], z[1:, :-1], z[1:, 1:]])
    ok = inside[:-1, :-1] & inside[:-1, 1:] & inside[1:, :-1] & inside[1:, 1:] & (np.ptp(corners, 0) < CUT)
    # How far the back of the body lies behind the front: rounded towards every edge, thin on the wings.
    to_edge = ndimage.distance_transform_edt(np.pad(ok, 1))[1:-1, 1:-1] * STEP / width
    pad = np.zeros(gy.shape)
    pad[:-1, :-1] = to_edge
    limit = np.where(wings[gy, gx] > 0.5, 0.02, 0.34)
    thick = np.sqrt(np.clip(pad, 0, 0.2) * 0.45)
    thick = np.maximum(np.minimum(ndimage.gaussian_filter(thick, 1.2), limit), 0.006)
    ray = (np.stack([np.zeros_like(z), np.zeros_like(z), -thick], -1)) @ rot.T
    back = front + ray

    # Behind every cut the farther layer goes on under the nearer one, so no slit opens between them.
    whole = inside[:-1, :-1] & inside[:-1, 1:] & inside[1:, :-1] & inside[1:, 1:]
    cut = whole & ~ok
    reach = ndimage.distance_transform_edt(~cut, return_indices=True)
    ci, cj = np.nonzero(whole & (reach[0] <= 5))
    ni, nj = reach[1][0][ci, cj], reach[1][1][ci, cj]
    far = corners[:, ni, nj]
    pick = far.argmax(0)
    far_z = far.max(0) + 0.01
    hidden = corners[:, ci, cj].max(0) < far_z - CUT * 0.5  # only under the nearer layer
    hidden |= reach[0][ci, cj] == 0
    ci, cj, ni, nj, pick, far_z = (v[hidden] for v in (ci, cj, ni, nj, pick, far_z))
    src_r, src_c = (ni + pick // 2) * STEP, (nj + pick % 2) * STEP
    quad = []
    for oy, ox in ((0, 0), (0, 1), (1, 0), (1, 1)):
        quad.append((unproject(((cj + ox) * STEP).astype(np.float32), ((ci + oy) * STEP).astype(np.float32), far_z) - centre) @ rot.T)
    under_pos = np.stack(quad, 1).reshape(-1, 3)
    under_uv = np.repeat(np.stack([src_c / size + 2.0, src_r / size], -1), 4, 0)  # + 2: drawn from the front only
    base = np.arange(len(ci)) * 4
    under = np.concatenate([np.stack([base, base + 1, base + 2], -1), np.stack([base + 1, base + 3, base + 2], -1)])

    n_side = front.shape[0] * front.shape[1]
    ids = np.arange(n_side).reshape(front.shape[:2])
    a, b, c, d = ids[:-1, :-1][ok], ids[:-1, 1:][ok], ids[1:, :-1][ok], ids[1:, 1:][ok]
    tri = np.concatenate([np.stack([a, b, c], -1), np.stack([b, d, c], -1)])
    faces = [tri, tri[:, ::-1] + n_side]
    # Close the sides: every edge used by one cell only joins front and back.
    edges = np.concatenate([tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]])
    key = np.minimum(edges[:, 0], edges[:, 1]) * n_side + np.maximum(edges[:, 0], edges[:, 1])
    _, where, count = np.unique(key, return_index=True, return_counts=True)
    rim = edges[where[count == 1]]
    faces += [np.stack([rim[:, 1], rim[:, 0], rim[:, 0] + n_side], -1),
              np.stack([rim[:, 1], rim[:, 0] + n_side, rim[:, 1] + n_side], -1)]
    faces = np.concatenate(faces)
    pos = np.concatenate([front.reshape(-1, 3), back.reshape(-1, 3)])
    uv = np.stack([gx / size, gy / size], -1).reshape(-1, 2)
    uv = np.concatenate([uv, uv])

    px, py = gx / k, gy / k
    neck = np.clip((NECK_ROOT - py) / (NECK_ROOT - NECK_TIP), 0, 1) * ((px > NECK_X[0]) & (px < NECK_X[1]))
    neck = neck * neck * (3 - 2 * neck) * (wings[gy, gx] < 0.5)
    wing = np.clip(np.where(px < 200, (215 - px) / 150, (px - 380) / 260), 0, 1) * (wings[gy, gx] > 0.5)
    chest = np.exp(-(((px - 255) / 90) ** 2 + ((py - 440) / 100) ** 2))
    glow = np.zeros(px.shape)  # free; her eye and throat glow in gaya.gdshader
    weight = np.stack([neck, wing, chest, glow], -1).reshape(-1, 4)
    under_weight = np.repeat(weight[(src_r // STEP) * gx.shape[1] + src_c // STEP] * [1, 1, 1, 0], 4, 0)
    weight = np.concatenate([weight, weight * [1, 1, 1, 0], under_weight])
    faces = np.concatenate([faces, under + len(pos)])
    pos, uv = np.concatenate([pos, under_pos]), np.concatenate([uv, under_uv])

    used, remap = np.unique(faces, return_inverse=True)
    faces = remap.reshape(-1, 3)
    pos, uv, weight = pos[used], uv[used], weight[used]
    pos[:, 1] -= np.percentile(pos[:, 1], 0.5)
    pos /= pos[:, 1].max()
    pos[:, 0] -= (pos[:, 0].min() + pos[:, 0].max()) / 2
    pos[:, 2] = (pos[:, 2] - pos[:, 2].max()) * DEPTH  # claws at z = 0, the body behind
    # Bend: heights become arc length along a spine that curls forward.
    s = np.linspace(0, 1.2, 600)
    t = np.clip((s - LEAN_FROM) / (1.0 - LEAN_FROM), 0, 1)
    angle = LEAN * t * t * (3 - 2 * t)
    spine_y = np.concatenate([[0], np.cumsum(np.cos(angle[:-1]) * np.diff(s))])
    spine_z = np.concatenate([[0], np.cumsum(np.sin(angle[:-1]) * np.diff(s))])
    chest = -0.21  # depth of the spine itself
    y, zz = np.clip(pos[:, 1], 0, 1.19), pos[:, 2] - chest
    # The wings only lean a little: they rise behind her.
    share = 1.0 - 0.65 * weight[:, 1]
    an = np.interp(y, s, angle) * share
    pos[:, 1] = y + (np.interp(y, s, spine_y) - y) * share - zz * np.sin(an)
    pos[:, 2] = chest + np.interp(y, s, spine_z) * share + zz * np.cos(an)
    fn = np.cross(pos[faces[:, 1]] - pos[faces[:, 0]], pos[faces[:, 2]] - pos[faces[:, 0]])
    nor = np.zeros_like(pos)
    for i in range(3):
        np.add.at(nor, faces[:, i], fn)
    nor /= np.linalg.norm(nor, axis=1, keepdims=True) + 1e-9
    front_side = nor[: int((used < n_side).sum())]
    if front_side[:, 2].mean() < 0:
        nor, faces = -nor, faces[:, ::-1]
    print("vertices %d triangles %d size %s" % (len(pos), len(faces), np.ptp(pos, 0).round(2)))
    with open(os.path.join(out, "gaya.bin"), "wb") as f:
        f.write(struct.pack("<II", len(pos), faces.size))
        for arr in (pos, nor, uv, weight):
            f.write(arr.astype("<f4").tobytes())
        f.write(faces.astype("<u4").tobytes())

    # Texture: colours spread past the outline (no white fringe), a little darker and older; relief from its detail.
    idx = ndimage.distance_transform_edt(~ndimage.binary_erosion(fg, iterations=1), return_distances=False, return_indices=True)
    skin = rgb[idx[0], idx[1]]
    big = os.path.join(src, "concept_x4.png")
    if os.path.exists(big):
        hi = Image.open(big).convert("RGB").resize((2048, 2048), Image.LANCZOS)
        m = np.asarray(Image.fromarray((fg * 255).astype(np.uint8)).resize((2048, 2048), Image.BILINEAR)) > 200
        lo = np.asarray(Image.fromarray(skin.astype(np.uint8)).resize((2048, 2048), Image.LANCZOS))
        skin = np.where(ndimage.binary_erosion(m, iterations=3)[..., None], np.asarray(hi), lo).astype(np.float32)
    lum = skin.mean(2)
    soft = ndimage.gaussian_filter(lum, skin.shape[0] / 60)
    edge = Image.fromarray((fg * 255).astype(np.uint8)).resize(skin.shape[1::-1], Image.BICUBIC).filter(ImageFilter.GaussianBlur(1.5))
    colour = Image.fromarray(np.clip(skin * 0.92, 0, 255).astype(np.uint8))
    colour.putalpha(edge)
    colour.save(os.path.join(out, "gaya.png"))
    relief = ndimage.gaussian_filter((lum - soft) / 255.0, 1.0)
    nx, ny = -ndimage.sobel(relief, 1) * 2.2, -ndimage.sobel(relief, 0) * 2.2
    nrm = np.stack([nx, -ny, np.ones_like(nx)], -1)
    nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8)).save(os.path.join(out, "gaya_n.png"))


if __name__ == "__main__":
    main()
