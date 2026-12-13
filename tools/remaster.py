"""Remaster assets derived from the original textures (never replacing them).

normal_map(image): tangent-space normal map (OpenGL convention, as Godot expects) from texture luminance.
upscale_dir(...):  optional AI upscaling with realesrgan-ncnn-vulkan, if the user installed it.

Usage:  python tools/remaster.py normals <level_dir>      write <name>_n.png next to every mat_*.png
        python tools/remaster.py upscale <levels_dir>     AI x4 textures + sprites -> *_hd.png (cached)
"""
import glob
import os
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image, ImageFilter

STRENGTH = 2.5


def normal_map(img: Image.Image, strength: float = STRENGTH) -> Image.Image:
    """Height = blurred luminance; normals from wrapped Sobel gradients (textures tile)."""
    rgba = np.asarray(img.convert("RGBA"), dtype=np.float32) / 255.0
    lum = rgba[..., 0] * 0.299 + rgba[..., 1] * 0.587 + rgba[..., 2] * 0.114
    h = np.asarray(Image.fromarray((lum * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.6)),
                   dtype=np.float32) / 255.0

    def sh(a, dy, dx):
        return np.roll(np.roll(a, dy, 0), dx, 1)

    gx = (sh(h, -1, -1) + 2 * sh(h, 0, -1) + sh(h, 1, -1)) - (sh(h, -1, 1) + 2 * sh(h, 0, 1) + sh(h, 1, 1))
    gy = (sh(h, -1, -1) + 2 * sh(h, -1, 0) + sh(h, -1, 1)) - (sh(h, 1, -1) + 2 * sh(h, 1, 0) + sh(h, 1, 1))
    # sh(a, 0, -1) is the right neighbor and sh(a, -1, 0) the one below, so gx/gy are +x/+y slopes.
    # Height rising to the right tilts the normal left; OpenGL maps (Godot) have green pointing up the image.
    n = np.stack([-gx * strength, gy * strength, np.ones_like(h)], axis=-1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    out = ((n * 0.5 + 0.5) * 255).astype(np.uint8)
    return Image.fromarray(out, "RGB")


def write_normals(level_dir: str) -> int:
    n = 0
    for png in glob.glob(os.path.join(level_dir, "mat_*.png")):
        if png.endswith("_n.png"):
            continue
        normal_map(Image.open(png)).save(png[:-4] + "_n.png")
        n += 1
    return n


def find_realesrgan():
    """Path to realesrgan-ncnn-vulkan(.exe): $REALESRGAN, PATH, or C:/dev/realesrgan."""
    cands = [os.environ.get("REALESRGAN", ""), shutil.which("realesrgan-ncnn-vulkan") or "",
             "C:/dev/realesrgan/realesrgan-ncnn-vulkan.exe"]
    return next((c for c in cands if c and os.path.isfile(c)), None)


def upscale_dir(src: str, dst: str, scale: int = 4, model: str = "realesrgan-x4plus") -> bool:
    """Upscales every PNG in src into dst. Returns False when the upscaler is not installed."""
    exe = find_realesrgan()
    if not exe:
        return False
    os.makedirs(dst, exist_ok=True)
    subprocess.run([exe, "-i", src, "-o", dst, "-s", str(scale), "-n", model, "-f", "png"], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return True


WALL_MODEL = "realesrgan-x4plus"        # painterly/realistic detail for tiling world textures
SPRITE_MODEL = "realesrgan-x4plus-anime"  # keeps the line art of sprites
SCALE = 4


def _fill_transparent(img: Image.Image) -> Image.Image:
    """RGB where transparent pixels take the color of their nearest opaque neighbors (no halo after upscaling)."""
    rgba = np.asarray(img.convert("RGBA"), dtype=np.float32)
    rgb, a = rgba[..., :3], (rgba[..., 3] > 0).astype(np.float32)
    acc, w = rgb * a[..., None], a.copy()
    out = rgb.copy()
    known = a > 0
    for _ in range(24):
        if known.all():
            break
        s_rgb = sum(np.roll(np.roll(acc, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1))
        s_w = sum(np.roll(np.roll(w, dy, 0), dx, 1) for dy in (-1, 0, 1) for dx in (-1, 0, 1))
        grow = (~known) & (s_w > 0)
        out[grow] = s_rgb[grow] / s_w[grow, None]
        acc[grow] = out[grow]
        w[grow] = 1.0
        known |= grow
    out[~known] = 0
    return Image.fromarray(out.astype(np.uint8), "RGB")


def upscale_levels(levels_dir: str, cache_dir: str) -> dict:
    """Writes <name>_hd.png (+ _hd_n.png for materials) for every mat_*.png and sprite_*.png of every level.

    World textures are tiled 3x3 before upscaling and the center is cropped, so they stay seamless.
    Sprites: RGB with transparent pixels filled from neighbors, alpha resized separately and thresholded.
    Results are cached by content hash, so textures shared between levels are upscaled once.
    """
    import hashlib

    jobs = {"wall": {}, "sprite": {}}  # hash -> list of destination paths
    sources = {}
    for png in glob.glob(os.path.join(levels_dir, "*", "*.png")):
        base = os.path.basename(png)
        if base.endswith(("_n.png", "_hd.png")) or not base.startswith(("mat_", "sprite_")):
            continue
        kind = "wall" if base.startswith("mat_") else "sprite"
        digest = hashlib.sha1(open(png, "rb").read()).hexdigest()[:16]
        jobs[kind].setdefault(digest, []).append(png)
        sources[digest] = png
    stats = {"wall": 0, "sprite": 0, "cached": 0}
    for kind, model in (("wall", WALL_MODEL), ("sprite", SPRITE_MODEL)):
        todo = [h for h in jobs[kind] if not os.path.isfile(os.path.join(cache_dir, kind, h + ".png"))]
        stats["cached"] += len(jobs[kind]) - len(todo)
        if todo:
            tmp_in, tmp_out = os.path.join(cache_dir, "tmp_in"), os.path.join(cache_dir, "tmp_out")
            shutil.rmtree(tmp_in, ignore_errors=True)
            shutil.rmtree(tmp_out, ignore_errors=True)
            os.makedirs(tmp_in)
            for h in todo:
                im = Image.open(sources[h])
                if kind == "wall":
                    rgb = im.convert("RGB")
                    w, hh = rgb.size
                    tiled = Image.new("RGB", (w * 3, hh * 3))
                    for x in range(3):
                        for y in range(3):
                            tiled.paste(rgb, (x * w, y * hh))
                    tiled.save(os.path.join(tmp_in, h + ".png"))
                else:
                    _fill_transparent(im).save(os.path.join(tmp_in, h + ".png"))
            if not upscale_dir(tmp_in, tmp_out, SCALE, model):
                raise RuntimeError("realesrgan-ncnn-vulkan not found (set REALESRGAN or install to C:/dev/realesrgan)")
            os.makedirs(os.path.join(cache_dir, kind), exist_ok=True)
            for h in todo:
                up = Image.open(os.path.join(tmp_out, h + ".png")).convert("RGB")
                src = Image.open(sources[h])
                if kind == "wall":
                    w, hh = src.size
                    up = up.crop((w * SCALE, hh * SCALE, 2 * w * SCALE, 2 * hh * SCALE))
                    if src.mode == "RGBA" and src.getextrema()[3][0] < 255:
                        up.putalpha(src.getchannel("A").resize(up.size, Image.LANCZOS).point(lambda v: 255 * (v > 127)))
                else:
                    alpha = src.convert("RGBA").getchannel("A").resize(up.size, Image.LANCZOS)
                    up.putalpha(alpha.point(lambda v: 255 * (v > 127)))
                up.save(os.path.join(cache_dir, kind, h + ".png"))
                stats[kind] += 1
            shutil.rmtree(tmp_in, ignore_errors=True)
            shutil.rmtree(tmp_out, ignore_errors=True)
        for h, dests in jobs[kind].items():
            hd = Image.open(os.path.join(cache_dir, kind, h + ".png"))
            for d in dests:
                hd.save(d[:-4] + "_hd.png")
                if kind == "wall":
                    normal_map(hd, STRENGTH / 2).save(d[:-4] + "_hd_n.png")
    return stats


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "normals":
        print(f"{write_normals(sys.argv[2])} normal maps written")
    elif len(sys.argv) == 3 and sys.argv[1] == "upscale":
        levels = sys.argv[2]
        print(upscale_levels(levels, os.path.join(os.path.dirname(os.path.abspath(levels)), "hd_cache")))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
