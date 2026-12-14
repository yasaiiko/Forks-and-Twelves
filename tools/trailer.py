"""Before/after trailer: clips of the original (your own recording of the DS game) and of the remaster
(tools/record.py), cut to the beat with transitions, title cards and the game's menu theme. Uses ffmpeg.

The DS picture (4:3) sits sharp and pixel-crisp over a blurred copy of itself, so nothing is letterboxed. Pairs go
DS -> "pixelize" -> remaster; scenes are joined with fades, wipes and circle opens. Title cards and labels are
drawn here (Pillow) in the game's font. Output: H.264 + AAC, 1920x1080 60 fps, small enough for Reddit.

Usage: python tools/trailer.py <ds_recording.mp4> <remaster_clips_dir> <music.wav> <out.mp4>
Edit SHOTS to change the cut.
"""
import os
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFilter, ImageFont

W, H, FPS = 1920, 1080, 60
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT = os.path.join(ROOT, "engine", "fonts", "IMFellEnglish-Regular.ttf")
DS_CROP = "960:720:220:0"  # the DS screen inside the emulator recording (1280x720)

RM = "remake.mp4"  # the remaster recording inside <remaster_clips_dir>
SPLIT_RM = 31.0  # where the remastered hall starts in it, for the side-by-side shot
# (kind, source, start s, length s, label, transition into the next shot)
SHOTS = [
    ("card", "open1", 0, 3.0, "", "fade"),
    ("ds", None, 43.5, 4.0, "NINTENDO DS  ·  2007", "pixelize"),
    ("rm", RM, 0.3, 3.6, "REMASTERED  ·  PC", "fadeblack"),
    ("ds", None, 60.0, 4.0, "NINTENDO DS  ·  2007", "pixelize"),
    ("rm", RM, 9.5, 5.0, "REMASTERED  ·  PC", "wipeleft"),
    ("ds", None, 80.0, 4.0, "NINTENDO DS  ·  2007", "pixelize"),
    ("rm", RM, 25.0, 4.5, "REMASTERED  ·  PC", "circleopen"),
    ("ds", None, 121.0, 3.5, "NINTENDO DS  ·  2007", "pixelize"),
    ("rm", RM, 50.8, 4.2, "REMASTERED  ·  PC", "slideleft"),
    ("ds", None, 126.0, 3.0, "NINTENDO DS  ·  2007", "pixelize"),
    ("rm", RM, 57.8, 4.5, "REMASTERED  ·  PC", "fadeblack"),
    ("card", "new_pc", 0, 2.4, "", "fade"),
    ("rm", RM, 69.0, 6.0, "REAL-TIME LIGHT  ·  60 FPS", "fadeblack"),
    ("split", None, 0, 5.0, "", "fade"),
    ("card", "end", 0, 6.0, "", None),
]
XFADE = 0.6
CARDS = {
    "open1": ["ORCS & ELVES", "Nintendo DS  ·  2007", "", "what if it came back...  on PC?"],
    "new_pc": ["MADE FOR PC", "mouse  ·  keyboard  ·  gamepad  ·  60 fps"],
    "end": ["FORKS AND TWELVES", "a free, open-source fan remaster of Orcs & Elves", "",
            "bring your own copy of the game  ·  no original files included",
            "github.com/yasaiiko/Forks-and-Twelves"],
}


def font(size):
    return ImageFont.truetype(FONT, size)


def card_png(path, lines):
    im = Image.new("RGB", (W, H), (8, 5, 3))
    # Warm vignette, like torchlight on stone.
    glow = Image.new("L", (W, H), 0)
    ImageDraw.Draw(glow).ellipse((W * 0.15, H * 0.05, W * 0.85, H * 0.95), fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(160))
    im = Image.composite(Image.new("RGB", (W, H), (70, 38, 14)), im, glow)
    d = ImageDraw.Draw(im)
    sizes = [120, 46, 30, 40, 34]
    y = H / 2 - sum(sizes[:len(lines)]) * 0.75
    for i, text in enumerate(lines):
        f = font(sizes[i] if i < len(sizes) else 34)
        colour = (250, 210, 120) if i == 0 else (232, 220, 196)
        w = d.textlength(text, font=f)
        d.text(((W - w) / 2 + 3, y + 4), text, font=f, fill=(0, 0, 0))
        d.text(((W - w) / 2, y), text, font=f, fill=colour)
        y += (sizes[i] if i < len(sizes) else 34) * 1.5
    im.save(path)


def label_png(path, text):
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    f = font(40)
    w = d.textlength(text, font=f)
    box = (70, H - 140, 70 + w + 60, H - 70)
    band = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(band).rounded_rectangle(box, 10, fill=(10, 6, 3, 175))
    im = Image.alpha_composite(im, band)
    d = ImageDraw.Draw(im)
    d.line((box[0] + 12, box[3] - 10, box[2] - 12, box[3] - 10), fill=(220, 170, 80, 230), width=2)
    d.text((box[0] + 30, box[1] + 12), text, font=f, fill=(250, 220, 150, 255))
    im.save(path)


def run(cmd):
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *cmd], check=True)


def shot(i, s, ds, clips, work):
    kind, src, start, length, label, _ = s
    out = os.path.join(work, f"s{i:02d}.mp4")
    enc = ["-r", str(FPS), "-c:v", "libx264", "-preset", "medium", "-crf", "17", "-pix_fmt", "yuv420p", "-an"]
    if kind == "card":
        png = os.path.join(work, f"card_{src}.png")
        card_png(png, CARDS[src])
        # A slow push-in on the still (one zoom step per output frame), faded in.
        run(["-loop", "1", "-framerate", str(FPS), "-t", str(length), "-i", png, "-vf",
             f"zoompan=z='min(1+0.0005*on,1.2)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=1:s={W}x{H}:fps={FPS},"
             f"fade=in:st=0:d=0.6", *enc, out])
        return out
    lab = os.path.join(work, f"label{i:02d}.png")
    label_png(lab, label)
    if kind == "ds":
        vf = (f"[0:v]crop={DS_CROP},split[a][b];[a]scale={W}:{H},boxblur=24:2,eq=brightness=-0.18:saturation=0.7[bg];"
              f"[b]scale=1440:1080:flags=neighbor[fg];[bg][fg]overlay=(W-w)/2:0,fps={FPS}[v];[v][1:v]overlay=0:0")
        run(["-ss", str(start), "-t", str(length), "-i", ds, "-i", lab, "-filter_complex", vf, *enc, out])
    elif kind == "rm":
        vf = f"[0:v]scale={W}:{H},fps={FPS}[v];[v][1:v]overlay=0:0"
        run(["-ss", str(start), "-t", str(length), "-i", os.path.join(clips, src), "-i", lab,
             "-filter_complex", vf, *enc, out])
    elif kind == "split":
        # Side by side: the DS hall and the remastered hall.
        vf = (f"[0:v]crop={DS_CROP},scale=960:720:flags=neighbor,pad=960:{H}:0:(oh-ih)/2:color=0x080503[l];"
              f"[1:v]scale=960:540,pad=960:{H}:0:(oh-ih)/2:color=0x080503[r];[l][r]hstack,fps={FPS}")
        run(["-ss", "86.0", "-t", str(length), "-i", ds, "-ss", str(SPLIT_RM), "-t", str(length),
             "-i", os.path.join(clips, RM), "-filter_complex", vf, *enc, out])
    return out


def main():
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    ds, clips, music, out = sys.argv[1:]
    work = tempfile.mkdtemp(prefix="ft_trailer_")
    files = [shot(i, s, ds, clips, work) for i, s in enumerate(SHOTS)]
    # Chain the shots with xfade transitions.
    inputs = []
    for f in files:
        inputs += ["-i", f]
    chain, last, t = [], "0:v", SHOTS[0][3]
    for i in range(1, len(files)):
        trans = SHOTS[i - 1][5] or "fade"
        offset = t - XFADE
        chain.append(f"[{last}][{i}:v]xfade=transition={trans}:duration={XFADE}:offset={offset:.3f}[x{i}]")
        last, t = f"x{i}", t + SHOTS[i][3] - XFADE
    total = t
    chain.append(f"[{last}]fade=out:st={total - 1.2:.2f}:d=1.2[vout]")
    audio = (f"[{len(files)}:a]atrim=0:{total:.2f},afade=in:st=0:d=1.5,afade=out:st={total - 2.5:.2f}:d=2.5,"
             f"volume=0.9[aout]")
    run([*inputs, "-stream_loop", "-1", "-i", music, "-filter_complex", ";".join(chain) + ";" + audio,
         "-map", "[vout]", "-map", "[aout]", "-c:v", "libx264", "-preset", "slow", "-crf", "20", "-pix_fmt", "yuv420p",
         "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", "-t", f"{total:.2f}", out])
    print(f"{out}: {total:.1f} s")


if __name__ == "__main__":
    main()
