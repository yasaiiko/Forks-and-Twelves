"""Interface art taken from the game's own textures (from the user's ROM, written to gamedata/ui/).

Runes: the rune lock texture (shader 440) is a 2x2 atlas of the four runes the lock shows around its D-pad:
yellow (top-left of the atlas, up on the lock), red (top-right, down), blue (bottom-left, right) and green
(bottom-right, left). Code digits map to the D-pad as 1 up, 2 right, 3 down, 4 left (assumed: the DS enters codes
with the +Control Pad; the clue texts and the lock use the same four runes, so the game stays solvable).
Writes rune_1.png .. rune_4.png (digit order) and, with Real-ESRGAN installed, rune_N_hd.png.

Usage: python tools/ui_assets.py <gamedata/data> <gamedata/ui>
"""
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remaster  # noqa: E402
import textures  # noqa: E402

RUNE_SHADER = 440
# Digit -> atlas cell (column, row) of the lock texture.
RUNE_CELLS = {1: (0, 0), 2: (0, 1), 3: (1, 0), 4: (1, 1)}


def export_runes(data_root: str, out: str) -> list:
    bank = textures.TextureBank(data_root)
    frame = bank.shaders[RUNE_SHADER][0]
    atlas = bank.image(frame.texture, frame.palette, color0_transparent=True, pad=False)
    w, h = atlas.width // 2, atlas.height // 2
    os.makedirs(out, exist_ok=True)
    tmp_in, tmp_out = os.path.join(out, "tmp_in"), os.path.join(out, "tmp_out")
    os.makedirs(tmp_in, exist_ok=True)
    written = []
    for digit, (cx, cy) in RUNE_CELLS.items():
        tile = atlas.crop((cx * w, cy * h, cx * w + w, cy * h + h)).convert("RGBA")
        path = os.path.join(out, f"rune_{digit}.png")
        tile.save(path)
        tile.convert("RGB").save(os.path.join(tmp_in, f"rune_{digit}.png"))
        written.append(path)
    if remaster.upscale_dir(tmp_in, tmp_out, remaster.SCALE, remaster.SPRITE_MODEL):
        for digit in RUNE_CELLS:
            src = os.path.join(tmp_out, f"rune_{digit}.png")
            dst = os.path.join(out, f"rune_{digit}_hd.png")
            up = Image.open(src).convert("RGBA")
            alpha = Image.open(os.path.join(out, f"rune_{digit}.png")).getchannel("A").resize(up.size, Image.LANCZOS)
            up.putalpha(alpha)  # the upscaler drops transparency: keep the tile's rounded corners
            up.save(dst)
            os.remove(src)
            written.append(dst)
    for d in (tmp_in, tmp_out):
        if os.path.isdir(d):
            for f in os.listdir(d):
                os.remove(os.path.join(d, f))
            os.rmdir(d)
    return written


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    for p in export_runes(sys.argv[1], sys.argv[2]):
        print(p)


if __name__ == "__main__":
    main()
