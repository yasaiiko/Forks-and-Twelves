"""First-person weapons from painted sheets on magenta (your own art, gamedata/ui/arms_sheet.jpg and
arms_sheet_2.jpg): each cell is cut, upscaled (Real-ESRGAN when installed), keyed to alpha and saved as
gamedata/ui/arm_<weapon>_0_hd.png, which viewmodel.gd prefers over the sprites of the ROM.

Usage: python tools/arms_sheet.py [gamedata/ui]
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
          ("arms_sheet_2.jpg", 2, 1, ["<war_hammer", "<flaming_sword"]),
          # The blow: raised (1) and landing, away from you (2).
          ("arms_sheet_3.jpg", 2, 2, ["<war_hammer_1", "war_hammer_2", "flaming_sword_1", "flaming_sword_2"])]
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


def main() -> None:
    ui = sys.argv[1] if len(sys.argv) > 1 else os.path.join("gamedata", "ui")
    cells = {}
    for file, cols, rows, names in SHEETS:
        path = os.path.join(ui, file)
        if not os.path.exists(path):
            print(file, "missing: skipped")
            continue
        sheet = Image.open(path).convert("RGB")
        w, h = sheet.width / cols, sheet.height / rows
        for i, name in enumerate(names):
            c, r = i % cols, i // cols
            cell = sheet.crop((round(c * w), round(r * h), round((c + 1) * w), round((r + 1) * h)))
            if name.startswith("<"):
                name, cell = name[1:], cell.transpose(Image.FLIP_LEFT_RIGHT)
            cells[name] = cell
    if os.path.exists(os.path.join(ui, "arms_hammer_blow.png")):
        cells.pop("war_hammer_2", None)  # a picture of its own: tools/blow_cut.py
    for name, im in enlarge(cells).items():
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
        out.save(os.path.join(ui, f"arm_{name if name[-1].isdigit() else name + '_0'}_hd.png"))
        print(name, out.size)


if __name__ == "__main__":
    main()
