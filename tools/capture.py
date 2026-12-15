"""Runs the game for automated captures and checks without disturbing whoever is using the computer.

The window opens off-screen, never takes keyboard focus and lets mouse clicks pass through (engine/override.cfg,
written for the run and removed afterwards); the game itself also ignores real input in these modes.

Even so, Windows can still bring that window to the front, so runs that open one are refused unless
CAPTURE_WINDOW=1 is set: only do that when nobody is using the computer. --headless runs are always allowed.

Usage: python tools/capture.py -- --map=map_m02 --no-intro --screenshot=C:/path/shot.png
       python tools/capture.py --headless -- --map=map_m02 --smoke-exit      (no window at all; no rendering)
Godot: GODOT_EXE, else C:/dev/godot/Godot_v4.8-stable_win64_console.exe
"""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENGINE = os.path.join(ROOT, "engine")
OVERRIDE = os.path.join(ENGINE, "override.cfg")
GODOT = os.environ.get("GODOT_EXE", r"C:\dev\godot\Godot_v4.8-stable_win64_console.exe")

SETTINGS = """[display]

window/size/no_focus=true
window/size/initial_position_type=0
window/size/initial_position=Vector2i(-4000, -4000)
"""


def main() -> int:
    args = sys.argv[1:]
    godot_args, user_args = (args[:args.index("--")], args[args.index("--") + 1:]) if "--" in args else ([], args)
    headless = "--headless" in godot_args
    if not headless and os.environ.get("CAPTURE_WINDOW") != "1":
        print("capture.py: this run would open a game window; set CAPTURE_WINDOW=1 to allow it, or use --headless",
              file=sys.stderr)
        return 3
    if not headless:
        with open(OVERRIDE, "w", encoding="utf-8") as f:
            f.write(SETTINGS)
    try:
        cmd = [GODOT, "--audio-driver", "Dummy", *godot_args, "--path", ENGINE, "--", *user_args]
        return subprocess.run(cmd, timeout=600).returncode
    finally:
        if not headless and os.path.exists(OVERRIDE):
            os.remove(OVERRIDE)


if __name__ == "__main__":
    sys.exit(main())
