"""Records a scene of the remake as a video, for trailers and devlogs: Godot's Movie Maker renders every frame at a
fixed frame rate (smooth whatever the machine), off-screen, then ffmpeg encodes it to H.264 MP4 with AAC audio.

The scene is driven by the game's own options, usually --autoplay (see main.gd) and --trailer (no hint text).
Usage: python tools/record.py <out.mp4> [--size 1920x1080] [--fps 60] -- --map=map_m01 --no-intro --trailer --autoplay=ww..x
"""
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import capture  # noqa: E402


def main() -> int:
    args = sys.argv[1:]
    if not args or "--" not in args:
        sys.exit(__doc__)
    own, game = args[:args.index("--")], args[args.index("--") + 1:]
    out = os.path.abspath(own[0])
    size = own[own.index("--size") + 1] if "--size" in own else "1920x1080"
    fps = own[own.index("--fps") + 1] if "--fps" in own else "60"
    w, h = size.split("x")
    work = tempfile.mkdtemp(prefix="ft_rec_")
    frames = os.path.join(work, "f.png").replace("\\", "/")
    try:
        sys.argv = ["capture.py", "--write-movie", frames, "--fixed-fps", fps, "--resolution", size, "--", *game]
        code = capture.main()
        pngs = sorted(f for f in os.listdir(work) if f.endswith(".png"))
        if not pngs:
            print("no frames recorded (exit %s)" % code)
            return 1
        cmd = ["ffmpeg", "-y", "-loglevel", "error", "-framerate", fps, "-i", os.path.join(work, "f%08d.png")]
        wav = os.path.join(work, "f.wav")
        if os.path.exists(wav):
            cmd += ["-i", wav, "-c:a", "aac", "-b:a", "192k"]
        cmd += ["-vf", f"scale={w}:{h}", "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p",
                "-shortest", out]
        subprocess.run(cmd, check=True)
        print(f"{out}: {len(pngs)} frames ({len(pngs) / float(fps):.1f} s)")
        return 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
