"""The wand's projectiles, drawn: gamedata/ui/bolt_<spell>.png, shown by Fx.bolt. From your own painted sheet
(gamedata/ui/bolts_sheet.jpg: 2x2 on black; force, fire, lightning, stun) or, without one, the sprites of the ROM.

Usage: python tools/bolt_sheet.py [gamedata]
"""
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import textures  # noqa: E402

SPELLS = [("force", 225), ("fire", 242), ("lightning", 243), ("stun", 230)]  # name, shader in the ROM
SIZE = 384


def cut(cell: Image.Image) -> Image.Image:
    """Black becomes transparent; colours keep their strength, so it stays a drawing and not a glow."""
    rgb = np.asarray(cell.convert("RGB"), dtype=np.float32) / 255
    top = rgb.max(axis=2)
    alpha = np.clip((top - 0.06) / 0.34, 0, 1)
    ys, xs = np.nonzero(alpha > 0.5)
    cy, cx = (ys.min() + ys.max()) / 2, (xs.min() + xs.max()) / 2
    half = int(max(np.ptp(ys), np.ptp(xs)) / 2 * 1.08)
    out = np.dstack([np.clip(rgb / np.maximum(alpha, 0.25)[..., None], 0, 1), alpha])
    im = Image.fromarray((out * 255).astype(np.uint8), "RGBA")
    return im.crop((int(cx) - half, int(cy) - half, int(cx) + half, int(cy) + half)).resize((SIZE, SIZE), Image.LANCZOS)


def main() -> None:
    root = sys.argv[1] if len(sys.argv) > 1 else "gamedata"
    sheet = os.path.join(root, "ui", "bolts_sheet.jpg")
    painted = Image.open(sheet) if os.path.exists(sheet) else None
    bank = None if painted else textures.TextureBank(os.path.join(root, "data"))
    for i, (name, shader) in enumerate(SPELLS):
        if painted:
            w, h = painted.width // 2, painted.height // 2
            im = cut(painted.crop((i % 2 * w, i // 2 * h, (i % 2 + 1) * w, (i // 2 + 1) * h)))
        else:
            stage = bank.shaders[shader][0]
            im = bank.image(stage.texture, stage.palette, True).convert("RGBA").resize((SIZE, SIZE), Image.LANCZOS)
        im.save(os.path.join(root, "ui", f"bolt_{name}.png"))
        print(f"bolt_{name}.png")


if __name__ == "__main__":
    main()
