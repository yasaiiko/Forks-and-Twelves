"""First-person weapons from painted sheets on magenta (your own art, gamedata/ui/arms_sheet.jpg and
arms_sheet_2.jpg): each cell is cut, upscaled (Real-ESRGAN when installed), keyed to alpha and saved as
gamedata/ui/arm_<weapon>_0_hd.png, which viewmodel.gd prefers over the sprites of the ROM.

Usage: python tools/arms_sheet.py [gamedata/ui] [only names that start so]
"""
import os
import sys
import tempfile

import numpy as np
from PIL import Image
from scipy import ndimage

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import icon_sheet  # noqa: E402
import remaster  # noqa: E402
import tex_paint  # noqa: E402

# file, columns, rows, names by cell; a leading "<" mirrors the picture
SHEETS = [("arms_sheet.jpg", 3, 2, ["crossbow", "heavy_crossbow", "war_bow", "phoenix_eggs", "medusa_scroll", "dragons_breath"]),
          ("arms_sheet_2.jpg", 2, 1, ["", "<flaming_sword"]),
          # The blow: raised (1) and landing, away from you (2).
          ("arms_sheet_3.jpg", 2, 2, ["", "", "flaming_sword_1", "flaming_sword_2"]),  # (then tools/sword_age.py)
          # The hammer, after the DS one: at rest, raised, landed, and held across as a guard (3).
          ("arms_sheet_4.jpg", 2, 2, ["war_hammer", "war_hammer_1", "war_hammer_2", "war_hammer_3"])]
GRAINY = ("war_hammer",)  # not upscaled by AI: that would polish the dirt off
HEIGHT = 900


def enlarge(cells: dict) -> dict:
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = os.path.join(tmp, "in"), os.path.join(tmp, "out")
        os.makedirs(src)
        for name, im in cells.items():
            im.save(os.path.join(src, name + ".png"))
        if not remaster.upscale_dir(src, dst):
            return cells
        return {name: Image.open(os.path.join(dst, name + ".png")).convert("RGB") for name in cells}


def grime(im: Image.Image) -> Image.Image:
    """Years of damp and blood: duller colours, brown blotches, darker towards the grip."""
    a = np.asarray(im).astype(np.float32) / 255
    rgb, rng = a[..., :3], np.random.default_rng(7)
    grey = rgb.mean(axis=2, keepdims=True)
    rgb = grey + (rgb - grey) * 0.72
    blot = ndimage.gaussian_filter(rng.standard_normal(grey.shape[:2]), 22) * 22 * 3.2
    fine = ndimage.gaussian_filter(rng.standard_normal(grey.shape[:2]), 3) * 3 * 2.2
    dirt = np.clip(0.34 + 0.22 * blot + 0.12 * fine, 0, 0.8)[..., None]
    rgb = rgb * (1 - dirt) + rgb * np.array([0.52, 0.42, 0.3]) * dirt
    rgb = np.clip((rgb - 0.02) * 0.95, 0, 1)
    return Image.fromarray((np.dstack([rgb, a[..., 3]]) * 255).astype(np.uint8), "RGBA")


def recede(im: Image.Image, near: float = 2.7) -> Image.Image:
    """Held out at arm's length: the grip close and thick, the head far and small."""
    w, h = im.size
    wide = int(w * near) + 4
    a = np.asarray(im).astype(np.float32)
    ys, xs = np.mgrid[0:h, 0:wide].astype(np.float32)
    v = ys / h
    grow = 1 + (near - 1) * np.clip((v - 0.3) / 0.7, 0, 1) ** 1.4
    coords = [ys, (xs - wide / 2) / grow + w / 2]
    out = np.dstack([ndimage.map_coordinates(a[..., k], coords, order=1) for k in range(4)])
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA")


def main() -> None:
    ui = sys.argv[1] if len(sys.argv) > 1 else os.path.join("gamedata", "ui")
    only = sys.argv[2] if len(sys.argv) > 2 else ""
    cells = {}
    for file, cols, rows, names in SHEETS:
        path = os.path.join(ui, file)
        if not os.path.exists(path):
            print(file, "missing: skipped")
            continue
        sheet = Image.open(path).convert("RGB")
        w, h = sheet.width / cols, sheet.height / rows
        for i, name in enumerate(names):
            if not name.lstrip("<").startswith(only) or not name:
                continue
            c, r = i % cols, i // cols
            cell = sheet.crop((round(c * w), round(r * h), round((c + 1) * w), round((r + 1) * h)))
            if name.startswith("<"):
                name, cell = name[1:], cell.transpose(Image.FLIP_LEFT_RIGHT)
            cells[name] = cell
    rough = {n: im for n, im in cells.items() if n.startswith(GRAINY)}
    fine = {n: im for n, im in cells.items() if n not in rough}
    for name, im in {**rough, **(enlarge(fine) if fine else {})}.items():
        keyed = icon_sheet.key_magenta(np.asarray(im).astype(np.float32) / 255.0)
        alpha = keyed[..., 3]
        # Crumbs of a neighbouring cell at the border are not part of it.
        lab, n = ndimage.label(alpha > 0.25)
        sizes = ndimage.sum(alpha > 0.25, lab, range(1, n + 1))
        keep = np.isin(lab, [i + 1 for i, s in enumerate(sizes) if s > max(sizes) * 0.0015])
        keyed[..., 3] = np.where(ndimage.binary_dilation(keep, iterations=3), alpha, 0)
        out = Image.fromarray((np.clip(keyed, 0, 1) * 255).astype(np.uint8), "RGBA")
        out = out.crop(out.getchannel("A").point(lambda v: 255 if v > 40 else 0).getbbox())
        out = tex_paint.bleed(out)
        out = out.resize((round(out.width * HEIGHT / out.height), HEIGHT), Image.LANCZOS)
        if name.startswith(GRAINY):
            out = grime(out)
            if name == "war_hammer_2":
                out = recede(out)
        out.save(os.path.join(ui, f"arm_{name if name[-1].isdigit() else name + '_0'}_hd.png"))
        print(name, out.size)


if __name__ == "__main__":
    main()
