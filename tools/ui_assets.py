"""Interface and first-person art taken from the game's own data (the user's ROM), written to gamedata/ui/.

Every piece is saved at its original size (name.png) and, with Real-ESRGAN installed, upscaled 4x with the original
transparency kept (name_hd.png).

Runes: the rune lock texture (shader 440) is a 2x2 atlas of the four runes the lock shows around its D-pad:
yellow (top-left of the atlas, up on the lock), red (top-right, down), blue (bottom-left, right) and green
(bottom-right, left). Code digits map to the D-pad as 1 up, 2 right, 3 down, 4 left (assumed: the DS enters codes
with the +Control Pad; the clue texts and the lock use the same four runes, so the game stays solvable).

Top-screen HUD (textures 600+): heart fill and outline (606, 607) for health, the armor shield (atlas 603), the
gold frame of the wand box (atlas 602), the enemy health bar (604) and its name plate (609). The wand Ellon's face
for the wand box comes from UI shapes 42-44 (eye closed, glowing, open).

First-person weapons (textures 209-219, frame 0 = at rest, the last frame = the swing): sword 210, flaming sword
211 (frames 0-3 animate the flame), wand 209, war hammer 218.

Usage: python tools/ui_assets.py <gamedata/data> <gamedata/ui>
"""
import json
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import remaster  # noqa: E402
import textures  # noqa: E402
import ui_shapes  # noqa: E402

RUNE_SHADER = 440
# Digit -> atlas cell (column, row) of the lock texture.
RUNE_CELLS = {1: (0, 0), 2: (0, 1), 3: (1, 0), 4: (1, 1)}
# name -> (shader, frame, crop box or None)
HUD = {
    "heart_fill": (606, 0, None),
    "heart_outline": (607, 0, None),
    "shield": (603, 0, (51, 13, 63, 26)),
    "wand_frame": (602, 0, (0, 21, 38, 64)),
    "enemy_bar": (604, 0, None),
    "name_plate": (609, 0, None),
}
WEAPONS = {"sword": 210, "flaming_sword": 211, "wand": 209, "war_hammer": 218}
ELLON_SHAPES = {"ellon_0": 42, "ellon_1": 43, "ellon_2": 44}


def _pieces(data_root: str) -> dict:
    bank = textures.TextureBank(data_root)

    def tex(shader: int, frame: int) -> Image.Image:
        s = bank.shaders[shader][frame]
        return bank.image(s.texture, s.palette, color0_transparent=True, pad=False).convert("RGBA")

    out = {}
    atlas = tex(RUNE_SHADER, 0)
    w, h = atlas.width // 2, atlas.height // 2
    for digit, (cx, cy) in RUNE_CELLS.items():
        out[f"rune_{digit}"] = atlas.crop((cx * w, cy * h, cx * w + w, cy * h + h))
    for name, (shader, frame, box) in HUD.items():
        im = tex(shader, frame)
        out[name] = im.crop(box) if box else im
    for name, shader in WEAPONS.items():
        for f in range(len(bank.shaders[shader])):
            out[f"{name}_{f}"] = tex(shader, f)
    shapes, srng, pals, prng = ui_shapes.load(data_root)
    pmap_path = os.path.join(os.path.dirname(data_root.rstrip("/\\")), "viewmodels", "ui_palette_map.json")
    if os.path.exists(pmap_path):
        with open(pmap_path) as f:
            pmap = json.load(f)
        for name, idx in ELLON_SHAPES.items():
            out[name] = ui_shapes.decode(shapes, srng[idx], ui_shapes.palette(pals, prng[pmap[idx]])).convert("RGBA")
    return out


def export(data_root: str, out: str) -> list:
    os.makedirs(out, exist_ok=True)
    tmp_in, tmp_out = os.path.join(out, "tmp_in"), os.path.join(out, "tmp_out")
    os.makedirs(tmp_in, exist_ok=True)
    pieces = _pieces(data_root)
    written = []
    for name, im in pieces.items():
        path = os.path.join(out, f"{name}.png")
        im.save(path)
        remaster._fill_transparent(im).convert("RGB").save(os.path.join(tmp_in, f"{name}.png"))
        written.append(path)
    if remaster.upscale_dir(tmp_in, tmp_out, remaster.SCALE, remaster.SPRITE_MODEL):
        for name, im in pieces.items():
            src = os.path.join(tmp_out, f"{name}.png")
            up = Image.open(src).convert("RGBA")
            up.putalpha(im.getchannel("A").resize(up.size, Image.LANCZOS))  # the upscaler drops transparency
            dst = os.path.join(out, f"{name}_hd.png")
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
    for p in export(sys.argv[1], sys.argv[2]):
        print(p)


if __name__ == "__main__":
    main()
