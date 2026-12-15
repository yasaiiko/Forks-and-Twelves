"""Cuts the painted sheet of the dragon's nest (gamedata/gaya3d/nest_sheet.jpg, a 2x2 grid: coins, bone, egg shell,
banner on magenta) into gamedata/models/nest_<name>.png, with a normal map for the first three.

Usage: python tools/nest_textures.py [gamedata]
"""
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import icon_sheet  # noqa: E402
import remaster  # noqa: E402
import tex_paint  # noqa: E402


def main() -> None:
    root = sys.argv[1] if len(sys.argv) > 1 else "gamedata"
    out = os.path.join(root, "models")
    os.makedirs(out, exist_ok=True)
    im = Image.open(os.path.join(root, "gaya3d", "nest_sheet.jpg")).convert("RGB")
    h = im.width // 2
    for i, name in enumerate(("gold", "bone", "egg")):
        c, r = i % 2, i // 2
        cut = im.crop((c * h + 6, r * h + 6, c * h + h - 6, r * h + h - 6)).resize((1024, 1024), Image.LANCZOS)
        cut = tex_paint.wrap_edges(cut, 48)
        cut.save(os.path.join(out, f"nest_{name}.png"))
        remaster.normal_map(cut, remaster.STRENGTH * 1.3).save(os.path.join(out, f"nest_{name}_n.png"))
    banner = np.asarray(im.crop((h + 4, h + 4, 2 * h - 4, 2 * h - 4))).astype(np.float32) / 255.0
    cut = Image.fromarray((icon_sheet.key_magenta(banner) * 255).astype(np.uint8), "RGBA")
    cut = tex_paint.bleed(cut.crop(cut.getchannel("A").point(lambda v: 255 if v > 128 else 0).getbbox()))
    cut.save(os.path.join(out, "nest_banner.png"))
    print("banner", cut.size)


if __name__ == "__main__":
    main()
