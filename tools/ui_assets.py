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
    "wand_box": (209, 0, (44, 0, 96, 64)),  # Ellon, the golden wand, without the hand (the DS wand box)
}
# Pieces shown large (first-person weapons, the wand box and frame): two 4x passes with a soft upscaled mask (8x).
SMOOTH_PREFIXES = ("sword_", "flaming_sword_", "wand_", "war_hammer_")
WEAPONS = {"sword": 210, "flaming_sword": 211, "wand": 209, "war_hammer": 218}
ELLON_SHAPES = {"ellon_0": 42, "ellon_1": 43, "ellon_2": 44}
# Tool belt (DS bottom screen): UI shape -> name, with a crop box for the weapon icon strip (shape 2).
BELT_SHAPES = {
    "icon_wand": (2, (0, 0, 26, 25)), "icon_sword": (2, (0, 25, 26, 52)), "icon_flaming_sword": (2, (0, 52, 26, 77)),
    "icon_vorpal_sword": (2, (0, 77, 26, 104)), "icon_crossbow": (2, (0, 104, 26, 130)),
    "icon_heavy_crossbow": (2, (0, 130, 26, 156)), "icon_war_hammer": (2, (0, 200, 26, 228)),
    "icon_potion": (20, None), "icon_large_potion": (21, None), "icon_scroll": (109, None), "icon_ring": (123, None),
    "dpad_down": (258, None),
    "spell_fire": (300, None), "spell_force": (302, None), "spell_lightning": (304, None), "spell_stun": (306, None),
}
# The USE medallion per language (shapes 324-329, in the game's language order).
USE_SHAPES = {"Dutch": 324, "English": 325, "French": 326, "German": 327, "Italian": 328, "Spanish": 329}


def _drop_junk(im: Image.Image) -> Image.Image:
    """UI shapes often carry a band of junk rows under the art: cut at the first empty row in the lower part."""
    import numpy as np
    a = np.asarray(im)[..., 3] > 0
    empty = [y for y in range(a.shape[0]) if not a[y].any() and y > a.shape[0] * 0.55]
    return im.crop((0, 0, im.width, empty[0])) if empty else im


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
        def shape(idx):
            return ui_shapes.decode(shapes, srng[idx], ui_shapes.palette(pals, prng[pmap[idx]])).convert("RGBA")

        for name, idx in ELLON_SHAPES.items():
            out[name] = shape(idx)
        for name, (idx, box) in BELT_SHAPES.items():
            im = shape(idx)
            im = im.crop(box) if box else _drop_junk(im)
            bbox = im.getbbox()
            out[name] = im.crop(bbox) if bbox else im
        # The D-pad: the clean down arrow (258) turned for the other three; the lit state is brightened.
        down = out["dpad_down"]
        turns = {"down": down, "up": down.rotate(180, expand=True), "left": down.rotate(-90, expand=True),
                 "right": down.rotate(90, expand=True)}
        for k, im in turns.items():
            out[f"dpad_{k}"] = im
            lit = Image.eval(im.convert("RGB"), lambda v: min(255, int(v * 1.45) + 20)).convert("RGBA")
            lit.putalpha(im.getchannel("A"))
            out[f"dpad_{k}_lit"] = lit
        for lang, idx in USE_SHAPES.items():
            out[f"use_{lang.lower()}"] = shape(idx)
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
    import viewmodels
    smooth = {n for n in pieces if n.startswith(SMOOTH_PREFIXES)}
    for name in sorted(smooth):
        hd = viewmodels.upscale_hd(pieces[name], out, name)
        if hd is not None and hd.convert("L").getextrema()[1] > 8:
            hd.save(os.path.join(out, f"{name}_hd.png"))
            written.append(os.path.join(out, f"{name}_hd.png"))
            os.remove(os.path.join(tmp_in, f"{name}.png"))
    tmp_hd = os.path.join(out, "tmp_hd")
    if os.path.isdir(tmp_hd):
        import shutil
        shutil.rmtree(tmp_hd)
    if remaster.upscale_dir(tmp_in, tmp_out, remaster.SCALE, remaster.SPRITE_MODEL):
        for name, im in pieces.items():
            src = os.path.join(tmp_out, f"{name}.png")
            if not os.path.exists(src):
                continue  # done by the smooth path
            up = Image.open(src).convert("RGBA")
            os.remove(src)
            dst = os.path.join(out, f"{name}_hd.png")
            if up.convert("L").getextrema()[1] < 8 and im.convert("L").getextrema()[1] > 30:
                # The GPU upscaler sometimes returns black frames: keep the original-size art instead.
                print(f"warning: upscale of {name} came out black; skipped")
                if os.path.exists(dst):
                    os.remove(dst)
                continue
            up.putalpha(im.getchannel("A").resize(up.size, Image.LANCZOS))  # the upscaler drops transparency
            up.save(dst)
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
