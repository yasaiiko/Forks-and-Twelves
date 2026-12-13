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


def height_map(img: Image.Image) -> Image.Image:
    """Height for parallax: bright stone = high, dark mortar/cracks = deep. Contrast-stretched, softened."""
    lum = np.asarray(img.convert("L"), np.float32)
    lo, hi = np.percentile(lum, 3), np.percentile(lum, 97)
    h = np.clip((lum - lo) / max(hi - lo, 1), 0, 1) ** 0.8
    return Image.fromarray((h * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(1.2))


def classify(img: Image.Image) -> str:
    """Coarse material class from color statistics: lava, metal, wood or stone."""
    hsv = np.asarray(img.convert("RGB").convert("HSV"), np.float32) / 255.0
    h, sat, val = hsv[..., 0].mean(), hsv[..., 1].mean(), hsv[..., 2].mean()
    hot = ((hsv[..., 0] < 0.12) & (hsv[..., 1] > 0.6) & (hsv[..., 2] > 0.7)).mean()
    if hot > 0.25:
        return "lava"
    if sat < 0.18 and hsv[..., 2].std() > 0.18:
        return "metal"
    if 0.03 < h < 0.13 and sat > 0.35:
        return "wood"
    return "stone"


# class -> (base roughness, roughness variation, metallic)
PBR = {"stone": (0.82, 0.25, 0.0), "wood": (0.7, 0.2, 0.0), "metal": (0.35, 0.3, 0.75), "lava": (0.6, 0.2, 0.0)}


def pbr_maps(img: Image.Image, height: Image.Image):
    """Roughness (raised parts are worn smoother, cracks rougher) and ambient occlusion (cavities darker)."""
    cls = classify(img)
    base, var, metal = PBR[cls]
    h = np.asarray(height, np.float32) / 255.0
    rough = np.clip(base + var * (0.5 - h), 0.05, 1.0)
    wide = np.asarray(height.filter(ImageFilter.GaussianBlur(6)), np.float32) / 255.0
    ao = np.clip(1.0 - 1.6 * np.maximum(wide - h, 0) - 0.25 * (1 - h), 0.25, 1.0)
    to_img = lambda a: Image.fromarray((a * 255).astype(np.uint8), "L")
    return cls, metal, to_img(rough), to_img(ao)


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
SPRITE_MODEL = "realesrgan-x4plus"  # chosen by the user over the anime model (variant 10)
SPRITE_STYLE = "v10b"  # v10b: separate soft drop shadow  # cache key: change when the sprite look changes
SCALE = 4


def palette_lock(rgb: Image.Image, reference: Image.Image) -> Image.Image:
    """Maps every pixel to the closest color of the original sprite (keeps the DS palette)."""
    ref = reference.convert("RGB").quantize(colors=256, method=Image.Quantize.MEDIANCUT)
    return rgb.convert("RGB").quantize(palette=ref, dither=Image.Dither.NONE).convert("RGB")


def outline(im: Image.Image, px: int = 3, color=(18, 12, 10)) -> Image.Image:
    """Dark outline around the opaque area, so sprites read clearly against the scene."""
    grown = im.getchannel("A").filter(ImageFilter.MaxFilter(px * 2 + 1))
    base = Image.new("RGBA", im.size, color + (0,))
    base.putalpha(grown)
    base.alpha_composite(im)
    return base


def hd2d_light(im: Image.Image, strength: float = 0.45, rim: float = 0.3) -> Image.Image:
    """HD-2D look: light the sprite with its own normal map (key top-left, warm rim from the right)."""
    n = np.asarray(normal_map(im.convert("RGB"), 3.0), np.float32) / 127.5 - 1
    key = np.array([-0.5, 0.6, 0.62])
    key /= np.linalg.norm(key)
    rim_dir = np.array([0.8, -0.2, 0.2])
    rim_dir /= np.linalg.norm(rim_dir)
    diffuse = np.clip(n @ key, 0, 1)
    rim_term = np.clip(n @ rim_dir, 0, 1) ** 3
    rgb = np.asarray(im.convert("RGB"), np.float32)
    out = rgb * ((1 - strength) + strength * 1.35 * diffuse)[..., None]
    out += rim * 255 * rim_term[..., None] * np.array([1.0, 0.7, 0.4])
    res = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))
    res.putalpha(im.getchannel("A"))
    return res


SHADOW_OPACITY = 0.6


def shadow_mask(original: Image.Image) -> Image.Image:
    """Drop shadow drawn into DS sprites: pure black (0,0,0) pixels in the lower 40% of the frame."""
    a = np.asarray(original.convert("RGBA"))
    mask = (a[..., 3] > 0) & (a[..., :3].max(-1) == 0)
    mask[: int(a.shape[0] * 0.6)] = False
    return Image.fromarray((mask * 255).astype(np.uint8), "L")


def style_sprite_frame(up_rgb: Image.Image, original: Image.Image) -> Image.Image:
    """Variant 10: AI-upscaled frame -> original palette -> crisp alpha -> HD-2D lighting -> outline.

    The baked drop shadow is kept apart: soft, semi-transparent black under the body, never lit or outlined.
    """
    size = up_rgb.size
    rgb = palette_lock(up_rgb, original)
    shadow_lo = shadow_mask(original)
    body_lo = Image.fromarray(np.where(np.asarray(shadow_lo) > 0, 0,
                                       np.asarray(original.convert("RGBA").getchannel("A"))).astype(np.uint8), "L")
    rgb.putalpha(body_lo.resize(size, Image.LANCZOS).point(lambda v: 255 * (v > 127)))
    body = outline(hd2d_light(rgb))
    soft = shadow_lo.resize(size, Image.LANCZOS).filter(ImageFilter.GaussianBlur(SCALE * 1.5))
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.putalpha(soft.point(lambda v: int(v * SHADOW_OPACITY)))
    out.alpha_composite(body)
    return out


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
    Sprites (variant 10): per frame, transparent pixels filled from neighbors, x4plus, original palette,
    crisp alpha, HD-2D self-lighting and a dark outline.
    Results are cached by content hash, so textures shared between levels are upscaled once.
    """
    import hashlib

    jobs = {"wall": {}, "sprite": {}}  # hash -> list of destination paths
    sources = {}
    for png in glob.glob(os.path.join(levels_dir, "*", "*.png")):
        base = os.path.basename(png)
        # Only original exports: skip every derived map (_n, _hd, _hd_n, _hd_h, _hd_r, _hd_ao).
        if "_hd" in base or base.endswith("_n.png") or not base.startswith(("mat_", "sprite_", "prop_")):
            continue
        kind = "sprite" if base.startswith("sprite_") else "wall"
        digest = hashlib.sha1(open(png, "rb").read()).hexdigest()[:16]
        jobs[kind].setdefault(digest, []).append(png)
        sources[digest] = png
    stats = {"wall": 0, "sprite": 0, "cached": 0}
    stats["sprite"], stats["cached"] = _upscale_sprites(jobs["sprite"], sources, cache_dir)
    for kind, model in (("wall", WALL_MODEL),):
        todo = [h for h in jobs[kind] if not os.path.isfile(os.path.join(cache_dir, kind, h + ".png"))]
        stats["cached"] += len(jobs[kind]) - len(todo)
        if todo:
            tmp_in, tmp_out = os.path.join(cache_dir, "tmp_in"), os.path.join(cache_dir, "tmp_out")
            shutil.rmtree(tmp_in, ignore_errors=True)
            shutil.rmtree(tmp_out, ignore_errors=True)
            os.makedirs(tmp_in)
            for h in todo:
                rgb = Image.open(sources[h]).convert("RGB")
                w, hh = rgb.size
                tiled = Image.new("RGB", (w * 3, hh * 3))
                for x in range(3):
                    for y in range(3):
                        tiled.paste(rgb, (x * w, y * hh))
                tiled.save(os.path.join(tmp_in, h + ".png"))
            if not upscale_dir(tmp_in, tmp_out, SCALE, model):
                raise RuntimeError("realesrgan-ncnn-vulkan not found (set REALESRGAN or install to C:/dev/realesrgan)")
            os.makedirs(os.path.join(cache_dir, kind), exist_ok=True)
            for h in todo:
                up = Image.open(os.path.join(tmp_out, h + ".png")).convert("RGB")
                src = Image.open(sources[h])
                w, hh = src.size
                up = up.crop((w * SCALE, hh * SCALE, 2 * w * SCALE, 2 * hh * SCALE))
                if src.mode == "RGBA" and src.getextrema()[3][0] < 255:
                    up.putalpha(src.getchannel("A").resize(up.size, Image.LANCZOS).point(lambda v: 255 * (v > 127)))
                up.save(os.path.join(cache_dir, kind, h + ".png"))
                stats[kind] += 1
            shutil.rmtree(tmp_in, ignore_errors=True)
            shutil.rmtree(tmp_out, ignore_errors=True)
        for h, dests in jobs[kind].items():
            hd = Image.open(os.path.join(cache_dir, kind, h + ".png"))
            for d in dests:
                hd.save(d[:-4] + "_hd.png")
                normal_map(hd, STRENGTH * 1.1).save(d[:-4] + "_hd_n.png")
                hm = height_map(hd)
                hm.save(d[:-4] + "_hd_h.png")
                cls, metal, rough, ao = pbr_maps(hd, hm)
                rough.save(d[:-4] + "_hd_r.png")
                ao.save(d[:-4] + "_hd_ao.png")
                with open(d[:-4] + "_hd.json", "w") as f:
                    f.write('{"class": "%s", "metallic": %.2f}' % (cls, metal))
    return stats


def _frame_counts(png: str) -> int:
    """Number of animation frames of a sprite strip, from its level.json."""
    import json

    with open(os.path.join(os.path.dirname(png), "level.json")) as f:
        level = json.load(f)
    name = os.path.basename(png)
    for t in level.get("things", []):
        if t.get("sprite") and t["sprite"]["texture"] == name:
            return int(t["sprite"]["frames"])
    return 1


def _upscale_sprites(jobs: dict, sources: dict, cache_dir: str):
    """Sprite strips, frame by frame (outlines never bleed into the next frame), styled as variant 10.

    Raw AI frames are cached in sprite_raw/, so changing the style only re-runs the cheap post-processing.
    """
    raw_dir = os.path.join(cache_dir, "sprite_raw")
    out_dir = os.path.join(cache_dir, "sprite_" + SPRITE_STYLE)
    frames = {}
    for h in jobs:
        strip = Image.open(sources[h]).convert("RGBA")
        n = _frame_counts(sources[h])
        fw = strip.width // n
        frames[h] = [strip.crop((k * fw, 0, (k + 1) * fw, strip.height)) for k in range(n)]
    need_ai = [(h, k) for h in jobs for k in range(len(frames[h]))
               if not os.path.isfile(os.path.join(raw_dir, f"{h}_{k}.png"))]
    if need_ai:
        tmp_in = os.path.join(cache_dir, "spr_in")
        shutil.rmtree(tmp_in, ignore_errors=True)
        os.makedirs(tmp_in)
        for h, k in need_ai:
            _fill_transparent(frames[h][k]).save(os.path.join(tmp_in, f"{h}_{k}.png"))
        if not upscale_dir(tmp_in, raw_dir, SCALE, SPRITE_MODEL):
            raise RuntimeError("realesrgan-ncnn-vulkan not found (set REALESRGAN or install to C:/dev/realesrgan)")
        shutil.rmtree(tmp_in, ignore_errors=True)
    todo = [h for h in jobs if not os.path.isfile(os.path.join(out_dir, h + ".png"))]
    os.makedirs(out_dir, exist_ok=True)
    for h in todo:
        fr0 = frames[h][0]
        strip = Image.new("RGBA", (fr0.width * SCALE * len(frames[h]), fr0.height * SCALE), (0, 0, 0, 0))
        for k, fr in enumerate(frames[h]):
            up = Image.open(os.path.join(raw_dir, f"{h}_{k}.png")).convert("RGB")
            strip.alpha_composite(style_sprite_frame(up, fr), (k * fr0.width * SCALE, 0))
        strip.save(os.path.join(out_dir, h + ".png"))
    for h, dests in jobs.items():
        hd = Image.open(os.path.join(out_dir, h + ".png"))
        normal = normal_map(hd.convert("RGB"), STRENGTH)
        for d in dests:
            hd.save(d[:-4] + "_hd.png")
            normal.save(d[:-4] + "_hd_n.png")
    return len(todo), len(jobs) - len(todo)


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
