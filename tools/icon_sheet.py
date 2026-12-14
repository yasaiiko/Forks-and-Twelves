"""Cuts a painted 4 x 4 item icon sheet (flat magenta background) into the game's item icons.

The sheet is art the user made for the project (generated with Gemini, kept in gamedata/ui, not in the repo):
the magenta is keyed out with a soft edge, pink fringes are pulled back to the neighbouring colours, and each
icon is trimmed, centred and scaled into a 256 x 256 square with a small margin.

Usage: python tools/icon_sheet.py gamedata/ui/item_icon_sheet.jpg [gamedata/ui] [--pixel 40]

--pixel N turns each icon into true low-resolution pixel art, like the DS / 90s PC inventories: reduced to N
pixels on its long side, hard-edged transparency, a 24-colour palette, then enlarged without smoothing.
Order of the cells, row by row: SHEET_ORDER.
"""
import os
import sys

import numpy as np
from PIL import Image

SHEET_ORDER = ["Armor Kit", "Champion's Brew", "Dwarven Ale", "Elven Ale",
               "Health Potion", "Lg. Health Potion", "Parasitic Brew", "Potion of Accuracy",
               "Potion of Avoidance", "Potion of Defense", "Potion of Haste", "Potion of Invisibility",
               "Potion of Remedy", "Potion of Strength", "Sarbok's Brew", "Troll's Blood Potion"]
OUT = 256
MARGIN = 0.06


def slug(name: str) -> str:
    return "icon_item_" + "".join(c if c.isalnum() else "_" for c in name.lower()).strip("_")


def key_magenta(rgb: np.ndarray) -> np.ndarray:
    """RGBA from RGB on magenta: alpha from how far a pixel is from magenta, then despill."""
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    # Magenta-ness: red and blue both high, green low.
    m = np.minimum(r, b) - g
    alpha = 1.0 - np.clip((m - 0.18) / (0.55 - 0.18), 0.0, 1.0)
    out = rgb.copy()
    # Despill: where magenta leaks in, pull red and blue down towards green.
    spill = np.clip(np.minimum(r, b) - g, 0, None)
    edge = (alpha < 0.999)[..., None]
    corr = np.stack([r - spill * 0.8, g, b - spill * 0.8], -1)
    out = np.where(edge, np.clip(corr, 0, 1), out)
    return np.dstack([out, alpha])


def pixelate(icon: Image.Image, n: int) -> Image.Image:
    s = n / max(icon.width, icon.height)
    small = icon.resize((max(1, round(icon.width * s)), max(1, round(icon.height * s))), Image.BOX)
    a = small.getchannel("A").point(lambda v: 255 if v > 110 else 0)
    rgb = small.convert("RGB").quantize(24, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")
    rgb.putalpha(a)
    k = max(1, int(OUT * (1 - 2 * MARGIN)) // n)
    return rgb.resize((rgb.width * k, rgb.height * k), Image.NEAREST)


def cut(sheet_path: str, out_dir: str, pixel: int = 0) -> None:
    im = Image.open(sheet_path).convert("RGB")
    w, h = im.size
    cw, ch = w / 4, h / 4
    rgb = np.asarray(im).astype(np.float32) / 255.0
    rgba = key_magenta(rgb)
    for k, name in enumerate(SHEET_ORDER):
        x0, y0 = int((k % 4) * cw), int((k // 4) * ch)
        cell = rgba[y0:int(y0 + ch), x0:int(x0 + cw)]
        a = cell[..., 3]
        ys, xs = np.nonzero(a > 0.08)
        if len(xs) == 0:
            continue
        cell = cell[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
        icon = Image.fromarray((cell * 255).astype(np.uint8), "RGBA")
        if pixel:
            icon = pixelate(icon, pixel)
        else:
            side = int(OUT * (1 - 2 * MARGIN))
            s = side / max(icon.width, icon.height)
            icon = icon.resize((max(1, round(icon.width * s)), max(1, round(icon.height * s))), Image.LANCZOS)
        canvas = Image.new("RGBA", (OUT, OUT), (0, 0, 0, 0))
        canvas.alpha_composite(icon, ((OUT - icon.width) // 2, (OUT - icon.height) // 2))
        canvas.save(os.path.join(out_dir, slug(name) + ".png"))
    print(f"{len(SHEET_ORDER)} icons cut from {sheet_path} -> {out_dir}")


if __name__ == "__main__":
    args = sys.argv[1:]
    px = 0
    if "--pixel" in args:
        i = args.index("--pixel")
        px = int(args[i + 1])
        del args[i:i + 2]
    if not args:
        sys.exit(__doc__)
    cut(args[0], args[1] if len(args) > 1 else os.path.dirname(args[0]), px)
