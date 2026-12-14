"""Draws the HD item icons of the tool belt and Gaya's store (no original art involved): glass potions, each with
its own liquid colour and flask, ale tankards and the armor kit. Drawn 4x supersampled, then reduced, so edges are
smooth at any size. Old-book style: dark ink outline, warm highlights.

Usage: python tools/item_icons.py [gamedata/ui] [--force]     writes icon_item_<name>.png (256 x 256)

Fallback art: the painted icons cut by tools/icon_sheet.py take precedence; existing files are kept unless
--force is given.
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

S = 1024          # drawing size (4x)
OUT = 256
INK = (28, 16, 10, 255)

# name: (flask shape, liquid rgb, glow)
POTIONS = {
    "Health Potion": ("round", (196, 28, 32), False),
    "Lg. Health Potion": ("large", (200, 24, 30), False),
    "Potion of Strength": ("tall", (226, 96, 30), False),
    "Potion of Accuracy": ("tall", (230, 196, 40), False),
    "Potion of Defense": ("tall", (96, 120, 170), False),
    "Potion of Haste": ("tall", (70, 190, 80), False),
    "Potion of Remedy": ("tall", (226, 236, 214), False),
    "Potion of Avoidance": ("tall", (40, 190, 210), False),
    "Potion of Invisibility": ("tall", (190, 180, 240), True),
    "Troll's Blood Potion": ("round", (110, 18, 20), False),
    "Champion's Brew": ("round", (232, 170, 40), True),
    "Parasitic Brew": ("round", (140, 60, 190), False),
}
ALES = {"Dwarven Ale": (150, 88, 36), "Elven Ale": (220, 170, 70), "Sarbok's Brew": (92, 56, 30)}


def slug(name: str) -> str:
    return "icon_item_" + "".join(c if c.isalnum() else "_" for c in name.lower()).strip("_")


def _shade(mask: Image.Image, top, bottom, light=(0.32, 0.28)) -> Image.Image:
    """Fills a mask with a vertical gradient plus a soft round light, as if lit from the upper left."""
    w, h = mask.size
    y = np.linspace(0, 1, h)[:, None]
    col = np.array(top)[None, None, :] * (1 - y[..., None]) + np.array(bottom)[None, None, :] * y[..., None]
    col = np.broadcast_to(col, (h, w, 3)).copy()
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.hypot(xx / w - light[0], yy / h - light[1])
    col *= (1.15 - 0.55 * np.clip(d, 0, 1))[..., None]
    im = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8), "RGB").convert("RGBA")
    im.putalpha(mask)
    return im


def _flask_mask(shape: str):
    """Returns (glass mask, bulb box, neck box) for a flask shape."""
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    if shape == "large":
        bulb = (150, 330, 874, 974)
        neck = (420, 150, 604, 400)
    elif shape == "tall":
        bulb = (300, 380, 724, 960)
        neck = (430, 150, 594, 420)
    else:
        bulb = (230, 400, 794, 964)
        neck = (440, 190, 584, 450)
    if shape == "tall":
        # A teardrop: round bottom, sides narrowing to the neck.
        cx = (bulb[0] + bulb[2]) / 2
        r = (bulb[2] - bulb[0]) / 2
        cy = bulb[3] - r
        d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
        d.polygon([(cx - r * 0.98, cy - r * 0.2), (neck[0] + 10, neck[3]), (neck[2] - 10, neck[3]),
                   (cx + r * 0.98, cy - r * 0.2)], fill=255)
    else:
        d.ellipse(bulb, fill=255)
    d.rounded_rectangle(neck, radius=30, fill=255)
    return m, bulb, neck


def potion(shape: str, liquid, glow: bool) -> Image.Image:
    glass, bulb, neck = _flask_mask(shape)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    # Ink outline: the glass grown a little, in dark ink.
    outline = glass.filter(ImageFilter.MaxFilter(29))
    out.paste(Image.new("RGBA", (S, S), INK), (0, 0), outline)
    # Glass body: pale, slightly see-through.
    out.alpha_composite(_shade(glass.point(lambda v: v * 0.38), (232, 240, 244), (176, 190, 198)))
    # Liquid: the lower part of the flask, darker at the bottom, with a lit surface.
    level = bulb[1] + (bulb[3] - bulb[1]) * (0.2 if shape != "tall" else 0.3)
    liq = Image.new("L", (S, S), 0)
    ImageDraw.Draw(liq).rectangle((0, level, S, S), fill=255)
    liq = ImageChops.multiply(liq, glass.filter(ImageFilter.MinFilter(25)))
    top = tuple(min(255, int(c * 1.25 + 20)) for c in liquid)
    bottom = tuple(int(c * 0.45) for c in liquid)
    out.alpha_composite(_shade(liq, top, bottom, light=(0.4, 0.45)))
    # Surface: a bright ellipse where the liquid meets the air.
    surf = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sx0, sx1 = _row_extent(liq, int(level) + 8)
    ImageDraw.Draw(surf).ellipse((sx0, level - 18, sx1, level + 30), fill=top + (200,))
    surf.putalpha(ImageChops.multiply(surf.getchannel("A"), glass))
    out.alpha_composite(surf)
    # A few bubbles.
    d = ImageDraw.Draw(out)
    cx = (bulb[0] + bulb[2]) / 2
    for (bx, by, br) in [(-60, 0.62, 16), (40, 0.75, 11), (-10, 0.86, 8), (80, 0.55, 7)]:
        y = bulb[1] + (bulb[3] - bulb[1]) * by
        if y > level + 30:
            d.ellipse((cx + bx - br, y - br, cx + bx + br, y + br), outline=top + (180,), width=5)
    # Glass highlights: a long curved streak on the left and a small spot.
    hl = Image.new("L", (S, S), 0)
    hd = ImageDraw.Draw(hl)
    w = bulb[2] - bulb[0]
    hd.arc((bulb[0] + w * 0.12, bulb[1] + w * 0.1, bulb[2] - w * 0.12, bulb[3] - w * 0.1), 150, 230, fill=235,
           width=int(w * 0.06))
    hd.ellipse((bulb[0] + w * 0.62, bulb[1] + w * 0.16, bulb[0] + w * 0.72, bulb[1] + w * 0.26), fill=200)
    hd.rectangle((neck[0] + 22, neck[1] + 70, neck[0] + 46, neck[3] - 20), fill=170)
    hl = ImageChops.multiply(hl.filter(ImageFilter.GaussianBlur(6)), glass)
    white = Image.new("RGBA", (S, S), (255, 252, 240, 255))
    white.putalpha(hl)
    out.alpha_composite(white)
    # Rim and cork.
    d = ImageDraw.Draw(out)
    d.rounded_rectangle((neck[0] - 26, neck[1] - 6, neck[2] + 26, neck[1] + 46), radius=18, fill=(150, 160, 168, 255),
                        outline=INK, width=14)
    cork = (neck[0] + 4, neck[1] - 110, neck[2] - 4, neck[1] + 4)
    d.rounded_rectangle(cork, radius=24, fill=(150, 104, 62, 255), outline=INK, width=14)
    for k in range(3):
        y = cork[1] + 30 + k * 26
        d.line((cork[0] + 22, y, cork[2] - 22, y + 6), fill=(112, 74, 42, 255), width=6)
    if shape == "large":
        # A leather strap with a brass buckle round the neck, and a parchment label: the "large" one.
        d.rectangle((neck[0] - 8, neck[3] - 70, neck[2] + 8, neck[3] - 30), fill=(96, 58, 30, 255), outline=INK, width=8)
        d.rectangle((neck[2] - 40, neck[3] - 76, neck[2] + 2, neck[3] - 24), outline=(212, 170, 70, 255), width=8)
        lab = (bulb[0] + 200, bulb[1] + 330, bulb[2] - 200, bulb[1] + 490)
        d.rounded_rectangle(lab, radius=14, fill=(232, 214, 170, 255), outline=INK, width=10)
        d.line((lab[0] + 40, (lab[1] + lab[3]) / 2, lab[2] - 40, (lab[1] + lab[3]) / 2), fill=(150, 30, 26, 255), width=26)
        d.line(((lab[0] + lab[2]) / 2, lab[1] + 30, (lab[0] + lab[2]) / 2, lab[3] - 30), fill=(150, 30, 26, 255), width=26)
    if glow:
        halo = out.getchannel("A").filter(ImageFilter.GaussianBlur(40)).point(lambda v: v * 0.45)
        g = Image.new("RGBA", (S, S), tuple(liquid) + (255,))
        g.putalpha(halo)
        g.alpha_composite(out)
        out = g
    return out


def _row_extent(mask: Image.Image, y: int):
    row = np.asarray(mask)[min(max(y, 0), S - 1)]
    xs = np.nonzero(row > 128)[0]
    return (int(xs[0]), int(xs[-1])) if len(xs) else (S // 2 - 50, S // 2 + 50)


def tankard(beer) -> Image.Image:
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(out)
    body = (250, 300, 700, 940)
    # Handle behind the body.
    d.rounded_rectangle((620, 420, 860, 800), radius=110, outline=INK, width=96)
    d.rounded_rectangle((620, 420, 860, 800), radius=110, outline=(120, 76, 40, 255), width=60)
    # Wooden staves.
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle(body, radius=40, fill=255)
    out.paste(Image.new("RGBA", (S, S), INK), (0, 0), m.filter(ImageFilter.MaxFilter(29)))
    out.alpha_composite(_shade(m, (176, 118, 64), (92, 56, 28)))
    d = ImageDraw.Draw(out)
    for x in range(body[0] + 75, body[2] - 20, 75):
        d.line((x, body[1] + 20, x, body[3] - 20), fill=(84, 50, 24, 255), width=7)
    # Iron bands with rivets.
    for y in (body[1] + 90, body[3] - 130):
        d.rectangle((body[0] - 8, y, body[2] + 8, y + 58), fill=(92, 92, 96, 255), outline=INK, width=10)
        d.line((body[0] + 10, y + 14, body[2] - 10, y + 14), fill=(170, 170, 176, 255), width=8)
        for x in range(body[0] + 50, body[2] - 20, 120):
            d.ellipse((x - 12, y + 18, x + 12, y + 42), fill=(190, 190, 196, 255))
    # Foam over the rim, spilling a little.
    foam = Image.new("L", (S, S), 0)
    fd = ImageDraw.Draw(foam)
    for (x, y, r) in [(300, 300, 80), (400, 260, 100), (520, 270, 95), (630, 300, 75), (350, 340, 60),
                      (600, 350, 55), (680, 380, 40)]:
        fd.ellipse((x - r, y - r, x + r, y + r), fill=255)
    out.paste(Image.new("RGBA", (S, S), INK), (0, 0), foam.filter(ImageFilter.MaxFilter(25)))
    out.alpha_composite(_shade(foam, (255, 250, 236), (214, 200, 170)))
    # The ale's colour shows in the foam's shadow.
    tint = Image.new("RGBA", (S, S), tuple(beer) + (255,))
    tint.putalpha(foam.filter(ImageFilter.GaussianBlur(10)).point(lambda v: v * 0.18))
    out.alpha_composite(tint)
    return out


def armor_kit() -> Image.Image:
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    # A kite shield of steel with a leather rim...
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).polygon([(200, 170), (824, 170), (824, 520), (512, 930), (200, 520)], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(3))
    out.paste(Image.new("RGBA", (S, S), INK), (0, 0), m.filter(ImageFilter.MaxFilter(31)))
    out.alpha_composite(_shade(m, (120, 80, 46), (70, 42, 22)))
    inner = m.filter(ImageFilter.MinFilter(61))
    out.alpha_composite(_shade(inner, (214, 218, 222), (110, 116, 124)))
    d = ImageDraw.Draw(out)
    d.line((512, 210, 512, 860), fill=(150, 156, 164, 255), width=18)
    for (x, y) in [(260, 220), (764, 220), (260, 480), (764, 480), (512, 860)]:
        d.ellipse((x - 18, y - 18, x + 18, y + 18), fill=(212, 170, 70, 255), outline=INK, width=6)
    # ...and a smith's hammer laid across it.
    ham = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    hd = ImageDraw.Draw(ham)
    hd.rounded_rectangle((470, 300, 540, 980), radius=26, fill=(132, 86, 46, 255), outline=INK, width=14)
    hd.rounded_rectangle((360, 220, 660, 360), radius=22, fill=(84, 86, 92, 255), outline=INK, width=16)
    hd.line((380, 250, 640, 250), fill=(170, 172, 180, 255), width=12)
    ham = ham.rotate(-38, resample=Image.BICUBIC, center=(512, 560))
    out.alpha_composite(ham)
    return out


def finish(im: Image.Image) -> Image.Image:
    # Soft shadow under the item, then reduce to the final size.
    a = im.getchannel("A")
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sh.putalpha(a.filter(ImageFilter.GaussianBlur(18)).point(lambda v: v * 0.45))
    base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    base.alpha_composite(sh, (14, 22))
    base.alpha_composite(im)
    return base.resize((OUT, OUT), Image.LANCZOS)


def main() -> None:
    args = [a for a in sys.argv[1:] if a != "--force"]
    force = "--force" in sys.argv
    out = args[0] if args else os.path.join("gamedata", "ui")
    os.makedirs(out, exist_ok=True)
    made = []
    for name, (shape, col, glow) in POTIONS.items():
        if force or not os.path.exists(os.path.join(out, slug(name) + ".png")):
            finish(potion(shape, col, glow)).save(os.path.join(out, slug(name) + ".png"))
        made.append(name)
    for name, col in ALES.items():
        if force or not os.path.exists(os.path.join(out, slug(name) + ".png")):
            finish(tankard(col)).save(os.path.join(out, slug(name) + ".png"))
        made.append(name)
    if force or not os.path.exists(os.path.join(out, slug("Armor Kit") + ".png")):
        finish(armor_kit()).save(os.path.join(out, slug("Armor Kit") + ".png"))
    made.append("Armor Kit")
    print(f"{len(made)} item icons -> {out}")


if __name__ == "__main__":
    main()
