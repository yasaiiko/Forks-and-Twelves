"""Cuts a painted 4 x 4 item icon sheet (flat magenta background) into the game's item icons.

The sheet is art the user made for the project (generated with Gemini, kept in gamedata/ui, not in the repo):
the magenta is keyed out with a soft edge, pink fringes are pulled back to the neighbouring colours, and each
icon is trimmed, centred and scaled into a 256 x 256 square with a small margin.

Usage: python tools/icon_sheet.py gamedata/ui/item_icon_sheet.jpg [gamedata/ui] [--pixel 40]
       python tools/icon_sheet.py --buttons gamedata/ui/button_sheet.jpg [gamedata/ui]
       python tools/icon_sheet.py --logo gamedata/ui/logo_sheet.jpg docs/logo.png       (title logo)
       python tools/icon_sheet.py --hud gamedata/ui/hud_sheet.jpg     (heart full / empty, shield; 3 x 1)
       python tools/icon_sheet.py --kit gamedata/ui/ui_kit_sheet.jpg [gamedata/ui]      (dark 3 x 3 UI kit)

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


## UI button sheet (2 x 2): wide button normal / highlighted, square arrow left / right.
BUTTONS = ["button_wide", "button_wide_hi", "button_left", "button_right"]


def cut_buttons(sheet_path: str, out_dir: str) -> None:
    """Keys and trims each cell, keeping its size and proportions (9-slice-free art drawn stretched to fit)."""
    im = Image.open(sheet_path).convert("RGB")
    w, h = im.size
    rgba = key_magenta(np.asarray(im).astype(np.float32) / 255.0)
    for k, name in enumerate(BUTTONS):
        x0, y0 = (k % 2) * w // 2, (k // 2) * h // 2
        cell = rgba[y0:y0 + h // 2, x0:x0 + w // 2]
        ys, xs = np.nonzero(cell[..., 3] > 0.5)
        cell = cell[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
        Image.fromarray((cell * 255).astype(np.uint8), "RGBA").save(os.path.join(out_dir, name + ".png"))
    print(f"{len(BUTTONS)} buttons cut from {sheet_path} -> {out_dir}")


## Dark UI kit (3 x 3), row by row.
KIT = ["button_wide", "button_wide_hi", "button_left", "button_right", "ui_title_plank", "ui_tab", "ui_tab_on",
       "ui_menu_bar", "ui_counter"]


def cut_grid(sheet_path: str, out_dir: str, names: list, cols: int, rows: int) -> None:
    """Keys and trims each cell of a cols x rows sheet, keeping each piece's own size and proportions."""
    im = Image.open(sheet_path).convert("RGB")
    w, h = im.size
    rgba = key_magenta(np.asarray(im).astype(np.float32) / 255.0)
    for k, name in enumerate(names):
        x0, y0 = (k % cols) * w // cols, (k // cols) * h // rows
        cell = rgba[y0:y0 + h // rows, x0:x0 + w // cols]
        ys, xs = np.nonzero(cell[..., 3] > 0.5)
        cell = cell[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
        Image.fromarray((cell * 255).astype(np.uint8), "RGBA").save(os.path.join(out_dir, name + ".png"))
    print(f"{len(names)} pieces cut from {sheet_path} -> {out_dir}")


def key_image(src: str, dst: str) -> None:
    """One picture on magenta (the title logo) -> trimmed transparent PNG."""
    rgba = key_magenta(np.asarray(Image.open(src).convert("RGB")).astype(np.float32) / 255.0)
    ys, xs = np.nonzero(rgba[..., 3] > 0.05)
    rgba = rgba[max(0, ys.min() - 4):ys.max() + 5, max(0, xs.min() - 4):xs.max() + 5]
    Image.fromarray((rgba * 255).astype(np.uint8), "RGBA").save(dst, optimize=True)
    print(f"{src} -> {dst}")


if __name__ == "__main__":
    args = sys.argv[1:]
    if args and args[0] == "--logo":
        key_image(args[1], args[2])
        sys.exit(0)
    if args and args[0] == "--hud":
        cut_grid(args[1], args[2] if len(args) > 2 else os.path.dirname(args[1]),
                 ["ui_heart_full", "ui_heart_empty", "ui_shield"], 3, 1)
        sys.exit(0)
    if args and args[0] == "--kit":
        cut_grid(args[1], args[2] if len(args) > 2 else os.path.dirname(args[1]), KIT, 3, 3)
        sys.exit(0)
    if args and args[0] == "--buttons":
        cut_buttons(args[1], args[2] if len(args) > 2 else os.path.dirname(args[1]))
        sys.exit(0)
    px = 0
    if "--pixel" in args:
        i = args.index("--pixel")
        px = int(args[i + 1])
        del args[i:i + 2]
    if not args:
        sys.exit(__doc__)
    cut(args[0], args[1] if len(args) > 1 else os.path.dirname(args[0]), px)
