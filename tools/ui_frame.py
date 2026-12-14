"""Builds the HUD frames (9-slice):

  wood_frame.png  the game's own dark wood planks with forged iron corners and rivets (wand box, info panels, menus)
  wood_bar.png    a long plank with iron bands and rivets for wide, low panels (the info bar); its middle tiles
                  seamlessly, so it never stretches
  npc_frame.png   spoken lines of other characters: dark cloth with a pale wispy border (the DS's NPC box)
  party_frame.png your party's lines (you, Ellon): night-blue cloth with a gilded wispy border (the DS's blue box)
  parchment.png   aged parchment with burnt, torn edges for dialogs and notes. Its middle is a seamless tile
                  (period = texture size - 2 * margin), so wide boxes repeat it instead of stretching it.

The wood is the remastered texture of the wooden wall planks (prop 139) exported by tools/export_level.py; the
iron is drawn here. Usage: python tools/ui_frame.py <gamedata/levels> <gamedata/ui>
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE = 192      # texture size; 9-slice margins are MARGIN on every side
MARGIN = 44
BORDER = 30     # wood thickness
WOOD = ("map_m01", "prop_139_hd.png")


def _wood_strip(wood: Image.Image, w: int, h: int, vertical: bool) -> Image.Image:
    """A plank cut from the texture with the grain along the strip."""
    src = wood.rotate(90, expand=True) if not vertical else wood
    src = src.resize((max(w, 1) * 2, max(h, src.height)))
    return src.crop((0, 0, w, h))


def _bevel(im: Image.Image, light: float, dark: float, width: int) -> Image.Image:
    a = np.asarray(im).astype(np.float32)
    h, w = a.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    edge_tl = np.clip(1 - np.minimum(xx, yy) / width, 0, 1)
    edge_br = np.clip(1 - np.minimum(w - 1 - xx, h - 1 - yy) / width, 0, 1)
    a[..., :3] *= (1 + light * edge_tl - dark * edge_br)[..., None]
    return Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))


def _rivet(d: ImageDraw.ImageDraw, x: float, y: float, r: float) -> None:
    d.ellipse((x - r - 1, y - r + 1, x + r + 1, y + r + 3), fill=(0, 0, 0, 150))
    d.ellipse((x - r, y - r, x + r, y + r), fill=(58, 54, 50, 255), outline=(18, 16, 14, 255))
    d.ellipse((x - r * 0.55, y - r * 0.6, x + r * 0.1, y - r * 0.05), fill=(150, 140, 128, 255))


def _iron_corner(size: int) -> Image.Image:
    """L-shaped forged bracket for the top-left corner (mirrored for the others)."""
    im = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    arm = int(size * 0.42)
    poly = [(2, 2), (size - 4, 2), (size - 4, arm * 0.62), (arm, arm), (arm * 0.62, size - 4), (2, size - 4)]
    d.polygon([(x + 2, y + 3) for x, y in poly], fill=(0, 0, 0, 140))
    d.polygon(poly, fill=(46, 43, 40, 255), outline=(12, 11, 10, 255))
    # Hammered look: noise and a highlight along the outer edges.
    a = np.asarray(im).astype(np.float32)
    rng = np.random.default_rng(7)
    noise = rng.normal(0, 9, a.shape[:2])
    mask = a[..., 3] > 0
    for c in range(3):
        a[..., c][mask] += noise[mask]
    im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    d.line([(4, size - 6), (4, 4), (size - 6, 4)], fill=(120, 112, 102, 255), width=2)
    for x, y in ((size * 0.22, size * 0.2), (size * 0.72, size * 0.17), (size * 0.18, size * 0.72)):
        _rivet(d, x, y, size * 0.075)
    return im


def build(levels: str, out: str) -> str:
    path = os.path.join(levels, *WOOD)
    if not os.path.exists(path):
        path = path.replace("_hd.png", ".png")
    wood = Image.open(path).convert("RGB")
    # Darken and warm it: old, oiled wood under torchlight.
    wa = np.asarray(wood).astype(np.float32) * np.array([0.78, 0.66, 0.55])
    wood = Image.fromarray(np.clip(wa, 0, 255).astype(np.uint8))

    im = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    o = MARGIN - BORDER  # outer inset: room for the shadow
    inner = (o + BORDER, o + BORDER, SIZE - o - BORDER, SIZE - o - BORDER)
    # Sunken well: near black, warmer toward the middle, with an inner shadow.
    well = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    wd = ImageDraw.Draw(well)
    wd.rectangle(inner, fill=(16, 10, 7, 235))
    im.alpha_composite(well)
    # Four planks, mitred at the corners.
    side = SIZE - 2 * o
    planks = {
        "top": (_wood_strip(wood, side, BORDER, False), (o, o)),
        "bottom": (_wood_strip(wood.transpose(Image.FLIP_TOP_BOTTOM), side, BORDER, False), (o, SIZE - o - BORDER)),
        "left": (_wood_strip(wood, BORDER, side, True), (o, o)),
        "right": (_wood_strip(wood.transpose(Image.FLIP_LEFT_RIGHT), BORDER, side, True), (SIZE - o - BORDER, o)),
    }
    for name, (strip, pos) in planks.items():
        strip = _bevel(strip.convert("RGBA"), 0.35, 0.45, 6)
        mask = Image.new("L", strip.size, 0)
        md = ImageDraw.Draw(mask)
        w, h = strip.size
        if name == "top":
            md.polygon([(0, 0), (w, 0), (w - BORDER, h), (BORDER, h)], fill=255)
        elif name == "bottom":
            md.polygon([(BORDER, 0), (w - BORDER, 0), (w, h), (0, h)], fill=255)
        elif name == "left":
            md.polygon([(0, 0), (w, BORDER), (w, h - BORDER), (0, h)], fill=255)
        else:
            md.polygon([(0, BORDER), (w, 0), (w, h), (0, h - BORDER)], fill=255)
        layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
        layer.paste(strip, pos, mask)
        im.alpha_composite(layer)
    d = ImageDraw.Draw(im)
    # Dark seams: outer edge, inner lip and the mitre joints.
    d.rectangle((o, o, SIZE - o - 1, SIZE - o - 1), outline=(10, 6, 4, 255), width=2)
    d.rectangle((inner[0] - 1, inner[1] - 1, inner[2], inner[3]), outline=(6, 4, 3, 255), width=3)
    for (x0, y0), (x1, y1) in (((o, o), inner[:2]), ((SIZE - o, o), (inner[2], inner[1])),
                               ((o, SIZE - o), (inner[0], inner[3])), ((SIZE - o, SIZE - o), inner[2:])):
        d.line([(x0, y0), (x1, y1)], fill=(14, 9, 6, 255), width=2)
    # Inner shadow on the well.
    sh = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.rectangle((inner[0], inner[1], inner[2], inner[1] + 8), fill=(0, 0, 0, 140))
    sd.rectangle((inner[0], inner[1], inner[0] + 8, inner[3]), fill=(0, 0, 0, 110))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(4)))
    # Iron corner brackets.
    corner = _iron_corner(MARGIN + 6)
    for flip_x, flip_y in ((False, False), (True, False), (False, True), (True, True)):
        c = corner
        if flip_x:
            c = c.transpose(Image.FLIP_LEFT_RIGHT)
        if flip_y:
            c = c.transpose(Image.FLIP_TOP_BOTTOM)
        x = SIZE - c.width - o + 3 if flip_x else o - 3
        y = SIZE - c.height - o + 3 if flip_y else o - 3
        im.alpha_composite(c, (int(x), int(y)))
    # Soft drop shadow around everything.
    alpha = im.getchannel("A")
    shadow = Image.new("RGBA", im.size, (0, 0, 0, 0))
    shadow.putalpha(alpha.point(lambda v: int(v * 0.55)).filter(ImageFilter.GaussianBlur(5)))
    final = Image.new("RGBA", im.size, (0, 0, 0, 0))
    final.alpha_composite(shadow, (2, 4))
    final.alpha_composite(im)
    os.makedirs(out, exist_ok=True)
    dst = os.path.join(out, "wood_frame.png")
    final.save(dst)
    return dst


PARCH_SIZE = 256
PARCH_MARGIN = 48


def _periodic_noise(n: int, rng, smooth: float) -> np.ndarray:
    """Seamless (periodic) noise: white noise low-passed in the frequency domain."""
    f = np.fft.fft2(rng.standard_normal((n, n)))
    ky = np.fft.fftfreq(n)[:, None]
    kx = np.fft.fftfreq(n)[None, :]
    k = np.sqrt(kx * kx + ky * ky)
    out = np.real(np.fft.ifft2(f * np.exp(-(k * smooth) ** 2)))
    return (out - out.mean()) / (out.std() + 1e-9)


def build_parchment(out: str) -> str:
    rng = np.random.default_rng(11)
    period = PARCH_SIZE - 2 * PARCH_MARGIN
    # Paper body: large blotches, fibres and fine grain, all with the middle's period.
    big = _periodic_noise(period, rng, 18)
    mid = _periodic_noise(period, rng, 6)
    fine = _periodic_noise(period, rng, 1.2)
    tile = 0.6 * big + 0.32 * mid + 0.08 * fine
    idx = (np.arange(PARCH_SIZE) - PARCH_MARGIN) % period
    body = tile[np.ix_(idx, idx)]
    base = np.array([214, 190, 146], np.float32)
    rgb = base[None, None, :] * (1 + 0.07 * body[..., None])
    rgb[..., 2] *= 1 - 0.03 * np.clip(big[np.ix_(idx, idx)], 0, None)  # yellowed stains
    # Edges: darkened, scorched and torn (only inside the margins, so the tiled middle stays seamless).
    yy, xx = np.mgrid[0:PARCH_SIZE, 0:PARCH_SIZE].astype(np.float32)
    edge = np.minimum.reduce([xx, yy, PARCH_SIZE - 1 - xx, PARCH_SIZE - 1 - yy])
    # Ragged outline: smooth bumps with the middle's period too, so tiled edges join without seams.
    rag = _periodic_noise(period, rng, 9) * 4.0 + _periodic_noise(period, rng, 3) * 1.2
    ragged = rag[np.ix_(idx, idx)]
    torn = edge + ragged - 10          # < 0: missing paper
    burn = np.clip(1 - (edge + ragged * 0.8 - 10) / 26, 0, 1) ** 1.8
    rgb *= (1 - 0.78 * burn)[..., None]
    rgb[..., 0] *= 1 + 0.06 * burn     # scorched paper turns brown-red, not grey
    alpha = np.clip(torn * 0.45, 0, 1) * 255
    img = np.dstack([np.clip(rgb, 0, 255), alpha]).astype(np.uint8)
    im = Image.fromarray(img, "RGBA")
    shadow = Image.new("RGBA", im.size, (0, 0, 0, 0))
    shadow.putalpha(im.getchannel("A").point(lambda v: int(v * 0.5)).filter(ImageFilter.GaussianBlur(4)))
    final = Image.new("RGBA", im.size, (0, 0, 0, 0))
    final.alpha_composite(shadow, (2, 4))
    final.alpha_composite(im)
    dst = os.path.join(out, "parchment.png")
    final.save(dst)
    return dst


BAR_MARGIN = 28
BAR_PERIOD = 96
BAR_H = 112
BAND = 11


def build_bar(levels: str, out: str) -> str:
    path = os.path.join(levels, *WOOD)
    if not os.path.exists(path):
        path = path.replace("_hd.png", ".png")
    # Grain along the plank: the wall texture turned on its side (it tiles, so the turn keeps it seamless).
    wood = Image.open(path).convert("RGB").rotate(90, expand=True).resize((BAR_PERIOD, BAR_PERIOD * 2), Image.LANCZOS)
    w = np.asarray(wood).astype(np.float32) * np.array([0.62, 0.52, 0.43])
    # Make it seamless across the period: blend with itself shifted half a period, weighted to the centre.
    ramp = 1 - np.abs(np.linspace(-1, 1, BAR_PERIOD))[None, :, None]
    w = w * ramp + np.roll(w, BAR_PERIOD // 2, axis=1) * (1 - ramp)
    width = 2 * BAR_MARGIN + BAR_PERIOD
    xs = (np.arange(width) - BAR_MARGIN) % BAR_PERIOD     # the wood repeats with the middle's period
    ys = np.linspace(20, BAR_PERIOD * 2 - 20, BAR_H).astype(int)
    rgb = w[np.ix_(ys, xs)]
    yy = np.arange(BAR_H)[:, None]
    shade = 1 - 0.35 * np.abs(yy - BAR_H / 2) / (BAR_H / 2)          # rounded plank
    rgb = rgb * shade[..., None]
    alpha = np.full((BAR_H, width), 235.0)
    im = Image.fromarray(np.dstack([np.clip(rgb, 0, 255), alpha]).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(im)
    # Iron bands along the top and bottom edges, with rivets every half period (seamless when tiled).
    for y0 in (0, BAR_H - BAND):
        for y in range(BAND):
            t = y / (BAND - 1)
            v = int(38 + 50 * (1 - abs(t - 0.35) * 1.6))
            d.line([(0, y0 + y), (width, y0 + y)], fill=(v, v - 3, v - 6, 255))
        d.line([(0, y0), (width, y0)], fill=(12, 11, 10, 255))
        d.line([(0, y0 + BAND - 1), (width, y0 + BAND - 1)], fill=(12, 11, 10, 255))
        for k in range(-1, 3):
            x = BAR_MARGIN + BAR_PERIOD * (0.25 + 0.5 * k)
            if 0 <= x <= width:
                _rivet(d, x, y0 + BAND / 2, 3.2)
    # End caps: forged iron plates over the plank ends.
    for left in (True, False):
        cap = Image.new("RGBA", (BAR_MARGIN, BAR_H), (0, 0, 0, 0))
        cd = ImageDraw.Draw(cap)
        cd.rectangle((0, 0, BAR_MARGIN - 1, BAR_H - 1), fill=(48, 45, 42, 255), outline=(12, 11, 10, 255))
        cd.line([(1, 1), (1, BAR_H - 2)], fill=(118, 110, 100, 255), width=2)
        for y in (BAR_H * 0.25, BAR_H * 0.5, BAR_H * 0.75):
            _rivet(cd, BAR_MARGIN / 2, y, 3.6)
        if not left:
            cap = cap.transpose(Image.FLIP_LEFT_RIGHT)
        im.alpha_composite(cap, (0 if left else width - BAR_MARGIN, 0))
    # No padding around it: the tiled middle must be exactly one period wide (margins = BAR_MARGIN).
    dst = os.path.join(out, "wood_bar.png")
    im.save(dst)
    return dst


def build_wisp(out: str, name: str, fill, edge, seed: int) -> str:
    """Dialog box for spoken lines, after the DS: a dark (or night-blue) cloth with a pale, wispy, frayed border.
    Seamless middle like the parchment (period = size - 2 * margin), so wide boxes tile instead of stretching."""
    rng = np.random.default_rng(seed)
    period = PARCH_SIZE - 2 * PARCH_MARGIN
    idx = (np.arange(PARCH_SIZE) - PARCH_MARGIN) % period
    cloth = (0.7 * _periodic_noise(period, rng, 14) + 0.3 * _periodic_noise(period, rng, 3))[np.ix_(idx, idx)]
    rgb = np.array(fill, np.float32)[None, None, :] * (1 + 0.12 * cloth[..., None])
    yy, xx = np.mgrid[0:PARCH_SIZE, 0:PARCH_SIZE].astype(np.float32)
    dist = np.minimum.reduce([xx, yy, PARCH_SIZE - 1 - xx, PARCH_SIZE - 1 - yy])
    wisp = (_periodic_noise(period, rng, 10) * 4.0 + _periodic_noise(period, rng, 4) * 1.6)[np.ix_(idx, idx)]
    band = np.exp(-((dist - 20 + wisp) / 4.0) ** 2)          # the pale frayed line
    glow = np.exp(-((dist - 20 + wisp) / 9.0) ** 2) * 0.35   # soft halo around it
    e = np.array(edge, np.float32)[None, None, :]
    rgb = rgb * (1 - np.clip(band + glow, 0, 1)[..., None]) + e * np.clip(band + glow, 0, 1)[..., None]
    alpha = np.clip((dist - 12 + wisp) / 4.0, 0, 1) * 238
    img = np.dstack([np.clip(rgb, 0, 255), alpha]).astype(np.uint8)
    dst = os.path.join(out, name + ".png")
    Image.fromarray(img, "RGBA").save(dst)
    return dst


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    print(build(sys.argv[1], sys.argv[2]))
    print(build_parchment(sys.argv[2]))
    print(build_bar(sys.argv[1], sys.argv[2]))
    print(build_wisp(sys.argv[2], "npc_frame", (18, 16, 15), (235, 232, 225), 21))      # characters
    print(build_wisp(sys.argv[2], "party_frame", (16, 22, 52), (225, 215, 170), 22))    # you and Ellon
