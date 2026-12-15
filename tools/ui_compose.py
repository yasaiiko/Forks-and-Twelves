"""Builds the framed UI pieces from the painted kit (tools/icon_sheet.py) and the background texture.

The frames from the sheet are hollow; here they get the dark granular background inside, so they can be used as
9-slice panels (wood_frame.png, wood_bar.png keep their old names: every menu and the HUD pick them up) and as
the wand window and enemy name plate of the HUD.

Usage: python tools/ui_compose.py [gamedata/ui]
Needs: panel_bg_source.jpg (any dark texture), ui_frame.png, ui_plate_3.png, ui_wand_frame.png, ui_enemy_plate.png,
ui_dialog_frame.png
"""
import os
import sys

import numpy as np
from PIL import Image, ImageEnhance

TILE = 256


def seamless(src: Image.Image, size: int = TILE) -> Image.Image:
    """A tileable square: the centre crop, blended with itself shifted by half, weighted towards the middle."""
    w, h = src.size
    s = min(w, h) // 2
    im = src.crop(((w - s) // 2, (h - s) // 2, (w + s) // 2, (h + s) // 2)).convert("RGB").resize((size, size), Image.LANCZOS)
    a = np.asarray(im).astype(np.float32)
    b = np.roll(np.roll(a, size // 2, 0), size // 2, 1)
    t = np.abs(np.linspace(-1, 1, size))
    edge = np.maximum(t[None, :], t[:, None])          # 0 in the middle, 1 at the borders
    wgt = np.clip((edge - 0.5) / 0.5, 0, 1)[..., None]  # use the shifted copy near the borders
    out = a * (1 - wgt) + b * wgt
    img = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))
    return ImageEnhance.Contrast(ImageEnhance.Brightness(img).enhance(1.25)).enhance(1.5)


def tiled(bg: Image.Image, size) -> Image.Image:
    out = Image.new("RGBA", size)
    for y in range(0, size[1], bg.height):
        for x in range(0, size[0], bg.width):
            out.paste(bg, (x, y))
    return out


def framed(frame: Image.Image, bg: Image.Image, size) -> Image.Image:
    """The background inside, then the hollow frame scaled to `size` on top."""
    f = frame.resize(size, Image.LANCZOS)
    out = tiled(bg, size)
    a = np.asarray(f.getchannel("A"))
    # Fill only inside the frame's outline: rows/columns between its first and last opaque pixels.
    mask = np.zeros(a.shape, np.uint8)
    cols = np.nonzero(a.max(0) > 128)[0]
    side = a[:, cols[0] + max(3, (cols[-1] - cols[0]) // 40)]  # a column through the left border (not ornaments)
    rows = np.nonzero(side > 128)[0]
    mask[rows[0] + 4:rows[-1] - 3, cols[0] + 4:cols[-1] - 3] = 255
    out.putalpha(Image.fromarray(mask))
    out.alpha_composite(f)
    return out


def medallion(ui: str, bg: Image.Image) -> None:
    """Gaya's portrait for the store: each head inside the round iron frame (ui_medallion_ring.png), over the dark
    granular background, its neck fading into the dark at the bottom of the window. -> gaya_medallion.png (3 frames)."""
    ring = Image.open(os.path.join(ui, "ui_medallion_ring.png")).convert("RGBA")
    heads = Image.open(os.path.join(ui, "gaya_head_hd.png")).convert("RGBA")
    a = np.asarray(ring.getchannel("A")) > 128
    h, w = a.shape
    # The window: walk out from the middle until the ring starts, both ways on both axes.
    cx, cy = w // 2, h // 2
    right = cx + int(np.argmax(a[cy, cx:]))
    left = cx - int(np.argmax(a[cy, :cx][::-1]))
    cx = (left + right) // 2
    down = cy + int(np.argmax(a[cy:, cx]))
    up = cy - int(np.argmax(a[:cy, cx][::-1]))
    cy = (up + down) // 2
    r = min(right - left, down - up) // 2 + 6
    yy, xx = np.mgrid[0:h, 0:w]
    d = np.hypot(xx - cx, yy - cy) / r
    hole = (d <= 1.0).astype(np.float32)
    fw = heads.width // 3
    frames = []
    for k in range(3):
        canvas = tiled(bg, (w, h))
        shade = np.clip(1.05 - 0.55 * d ** 2, 0.35, 1.0)  # darker towards the rim
        rgb = np.asarray(canvas.convert("RGB")).astype(np.float32) * shade[..., None] * 0.8
        canvas = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)).convert("RGBA")
        head = heads.crop((k * fw, 0, (k + 1) * fw, heads.height))
        bb = head.getbbox()
        head = head.crop(bb)
        scale = (2 * r * 0.86) / max(head.width, head.height)
        head = head.resize((int(head.width * scale), int(head.height * scale)), Image.NEAREST)
        # The neck melts into the dark: fade the lowest third of the head.
        ha = np.asarray(head.getchannel("A")).astype(np.float32)
        t = np.linspace(0, 1, head.height)[:, None]
        ha *= np.clip((1.0 - t) / 0.35, 0, 1)
        head.putalpha(Image.fromarray(ha.astype(np.uint8)))
        canvas.alpha_composite(head, (cx - head.width // 2, cy + r - head.height + int(r * 0.08)))
        out = np.asarray(canvas).copy()
        out[..., 3] = (hole * 255).astype(np.uint8)
        frame = Image.fromarray(out)
        frame.alpha_composite(ring)
        frames.append(frame)
    strip = Image.new("RGBA", (w * 3, h))
    for k, f in enumerate(frames):
        strip.paste(f, (k * w, 0))
    strip.save(os.path.join(ui, "gaya_medallion.png"))


def wand_glow(ui: str) -> None:
    """Ellon's cyan aura while it speaks (the DS draws one round the wand): a blurred glow of the golden wand alone
    (saturated yellow pixels, not the hand) of wand_0_hd.png -> wand_glow_hd.png, same size, drawn under it."""
    from PIL import ImageFilter
    im = Image.open(os.path.join(ui, "wand_0_hd.png")).convert("RGBA")
    a = np.asarray(im).astype(float)
    r, g, b, al = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    hi = np.maximum(np.maximum(r, g), b)
    sat = (hi - np.minimum(np.minimum(r, g), b)) / np.maximum(hi, 1)
    wand = (al > 100) & (sat > 0.6) & (g > 0.55 * r) & (b < 0.45 * g)
    m = Image.fromarray((wand * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(3))
    k = im.width // 40
    glow = m.filter(ImageFilter.MaxFilter(2 * (k // 2) + 1)).filter(ImageFilter.GaussianBlur(k * 1.6))
    out = np.zeros(a.shape, np.uint8)
    out[..., 0], out[..., 1], out[..., 2] = 60, 220, 255
    alpha = np.clip(np.asarray(glow).astype(float) * 2.2, 0, 255)
    # Fade towards the picture's edges (the wand's tip touches the top): no hard cut in the aura.
    h, w = alpha.shape
    edge = np.minimum.outer(np.minimum(np.arange(h), np.arange(h)[::-1]), np.minimum(np.arange(w), np.arange(w)[::-1]))
    alpha *= np.clip(edge / (k * 3.0), 0, 1)
    out[..., 3] = alpha.astype(np.uint8)
    Image.fromarray(out).save(os.path.join(ui, "wand_glow_hd.png"))


def wand_box_glow(ui: str) -> None:
    """Three cyan auras for Ellon in its HUD box, tight to wide (wand_box_glow_1..3.png, the size of
    wand_box_hd.png with a margin): ds_hud.gd cycles them, brighter while the wand speaks."""
    from PIL import ImageFilter
    im = Image.open(os.path.join(ui, "wand_box_hd.png")).convert("RGBA")
    pad = im.width // 3
    big = Image.new("L", (im.width + 2 * pad, im.height + 2 * pad), 0)
    big.paste(im.getchannel("A"), (pad, pad))
    for i, (grow, blur, gain) in enumerate([(5, 0.03, 2.0), (13, 0.08, 2.4), (23, 0.16, 2.8)], 1):
        r = int(im.width * blur)
        g = big.filter(ImageFilter.MaxFilter(grow)).filter(ImageFilter.GaussianBlur(max(1, r)))
        a = np.clip(np.asarray(g).astype(float) * gain, 0, 255)
        out = np.zeros((a.shape[0], a.shape[1], 4), np.uint8)
        out[..., 0], out[..., 1], out[..., 2] = 90 - i * 15, 215 - i * 15, 255
        out[..., 3] = (a * [1.0, 0.9, 0.8][i - 1]).astype(np.uint8)
        Image.fromarray(out).save(os.path.join(ui, f"wand_box_glow_{i}.png"))


def main() -> None:
    ui = sys.argv[1] if len(sys.argv) > 1 else os.path.join("gamedata", "ui")
    bg = seamless(Image.open(os.path.join(ui, "panel_bg_source.jpg")))
    bg.save(os.path.join(ui, "panel_bg.png"))
    load = lambda n: Image.open(os.path.join(ui, n + ".png")).convert("RGBA")
    framed(load("ui_frame"), bg, (256, 256)).save(os.path.join(ui, "wood_frame.png"))
    framed(load("ui_plate_3"), bg, (270, 100)).save(os.path.join(ui, "wood_bar.png"))
    framed(load("ui_wand_frame"), bg, (196, 196)).save(os.path.join(ui, "ui_wand_box.png"))
    framed(load("ui_enemy_plate"), bg, (314, 134)).save(os.path.join(ui, "ui_enemy_box.png"))
    framed(load("ui_dialog_frame"), bg, (302, 136)).save(os.path.join(ui, "ui_dialog_box.png"))
    if os.path.exists(os.path.join(ui, "ui_medallion_ring.png")) and os.path.exists(os.path.join(ui, "gaya_head_hd.png")):
        medallion(ui, bg)
    if os.path.exists(os.path.join(ui, "wand_box_hd.png")):
        wand_box_glow(ui)
    if os.path.exists(os.path.join(ui, "wand_0_hd.png")):
        wand_glow(ui)
    # The old HD versions would win over the new pieces (loaders prefer <name>_hd.png).
    for n in ("wood_frame", "wood_bar"):
        hd = os.path.join(ui, n + "_hd.png")
        if os.path.exists(hd):
            os.replace(hd, os.path.join(ui, n + "_hd_old.png"))
    print("panel_bg, wood_frame, wood_bar, ui_wand_box, ui_enemy_box, ui_dialog_box ->", ui)


if __name__ == "__main__":
    main()
