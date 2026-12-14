"""AI voices for the dialog lines of a level, generated locally with Coqui XTTS-v2 from the game's own text.

The engine writes the lines exactly as it shows them:
    godot --headless --path engine -- --map=map_m01 --lang=Spanish --dump-lines=gamedata/voices/map_m01_Spanish.json
This tool speaks each one with its role's voice and writes gamedata/voices/<Language>/<md5 of the text>.wav, which
the HUD plays when the line appears (audio.gd play_voice), with <map>_voices.json saying who speaks each line and
from which tile: characters sound from where they stand and are muffled through walls and closed doors; the
narrator and Ellon (the wand in your hand) are not positioned. Nothing generated is part of the repository.

Needs a Python with coqui-tts (e.g. C:\\dev\\tts\\venv): the first run downloads XTTS-v2 (~1.8 GB, Coqui Public
Model License: non-commercial use).
Usage: <tts python> tools/voices.py gamedata/voices/map_m01_Spanish.json [--refs C:\\dev\\tts\\refs] [--only narrator,guard]
       [--force]
"""
import hashlib
import json
import os
import re
import sys

import numpy as np
from scipy import signal

RATE = 24000  # XTTS output
LANG_CODES = {"Spanish": "es", "English": "en", "French": "fr", "German": "de", "Italian": "it", "Dutch": "nl"}
RUNE_WORDS = {
    "es": ["uno", "dos", "tres", "cuatro"], "en": ["one", "two", "three", "four"],
    "fr": ["un", "deux", "trois", "quatre"], "de": ["eins", "zwei", "drei", "vier"],
    "it": ["uno", "due", "tre", "quattro"], "nl": ["een", "twee", "drie", "vier"],
}
RUNES = "\u16a0\u16a2\u16a6\u16a8"

# Role -> (XTTS built-in speakers to try, in order; speaking speed; effect). With --refs <dir> (tools/voice_refs.py)
# each role is cloned from its clips <dir>/<role>_<n>.wav instead (real Castilian speakers): Castilian accent and a distinct voice per role.
SPEED = 1.25  # the playtest found the lines slow
VOICES = {
    "narrator": (["Damien Black", "Torcull Diarmuid", "Viktor Menelaos"], 0.92, "warm"),   # a man of about 40, chronicler
    "ellon": (["Dionisio Schuyler", "Andrew Chipper", "Luis Moray"], 1.0, "wand"),          # the talking wand
    "guard": (["Baldur Sanjin", "Craig Gutsy", "Abrahan Mack"], 0.97, "warm"),              # dwarf behind the door (muffled live)
    "nestri": (["Wulf Carlevaro", "Ludvig Milivoj", "Gilberto Mathias"], 0.9, "warm"),       # old, blinded dwarf
    "ghost": (["Ludvig Milivoj", "Kumar Dahl", "Ferran Simen"], 0.9, "ghost"),              # dwarven ghost
}

# Who speaks, per level: EV_DIALOG type (args[0]) 1 = Ellon (it talks for the party), 2/3 = narration (tutorials,
# journals, notes), 6 = the character at that tile. Messages and notes are narration.
CHARACTERS = {
    "map_m01": {(7, 3): "guard", (18, 17): "nestri", (24, 13): "ghost", (27, 13): "ghost", (27, 19): "ghost"},
}


def role_of(line: dict, level: str) -> str:
    if line["kind"] == "EV_WANDCHAT":
        return "ellon"
    if line["kind"] != "EV_DIALOG":
        return "narrator"
    if line["type"] == 1:
        return "ellon"
    if line["type"] == 6:
        return CHARACTERS.get(level, {}).get(tuple(line["cell"]), "narrator")
    return "narrator"


def speakable(text: str, lang: str) -> str:
    """What the voice says: no all-capitals heading, runes as numbers, dashes as pauses."""
    lines = text.split("\n")
    if len(lines) > 1 and len(lines[0]) < 48 and lines[0] == lines[0].upper():
        lines = lines[1:]
    t = " ".join(l.strip() for l in lines if l.strip())
    t = re.sub(r"^Ellon:\s*", "", t)
    words = RUNE_WORDS.get(lang, RUNE_WORDS["en"])
    t = re.sub("[" + RUNES + "](?:\\s*[" + RUNES + "])*",
               lambda m: ", ".join(words[RUNES.index(ch)] for ch in m.group() if ch in RUNES) + ".", t)
    t = re.sub(r"\s*(\u2014|--)\s*", ", ", t).replace("\u2026", "...")
    t = re.sub(r",\s*([,?!.])", r"\1", t)          # no comma right before closing punctuation
    t = re.sub(r"\s+([,?!.])", r"\1", t)
    # Shouted words in capitals are read as words, not spelled: ALTO -> Alto.
    t = re.sub(r"\b([A-ZÁÉÍÓÚÑÜ]{2,})\b", lambda m: m.group(1).capitalize(), t)
    t = re.sub(r"\s+", " ", t).strip(" ,")
    return t


# --- effects -------------------------------------------------------------------------------------------------
def _reverb(x, seconds, wet, seed=1, damp=4000):
    rng = np.random.default_rng(seed)
    n = int(RATE * seconds)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (RATE * seconds / 6.0))
    ir = signal.sosfilt(signal.butter(2, damp, fs=RATE, output="sos"), ir)
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    tail = signal.fftconvolve(x, ir)[: len(x) + n]
    out = np.zeros(len(tail))
    out[: len(x)] = x
    return out * (1 - wet) + tail * wet


def effect(x, kind):
    x = signal.sosfilt(signal.butter(2, 70, btype="high", fs=RATE, output="sos"), x)
    if kind == "muffled":
        # Through a thick wooden door: highs gone, a little of the room on the other side.
        x = signal.sosfilt(signal.butter(4, 650, fs=RATE, output="sos"), x)
        x = _reverb(x, 0.35, 0.22, damp=1200)
    elif kind == "ghost":
        x = _reverb(x, 1.6, 0.38, seed=3)
        t = np.arange(len(x)) / RATE
        x = x * (0.85 + 0.15 * np.sin(2 * np.pi * 5.5 * t))
    elif kind == "wand":
        d = int(0.013 * RATE)
        t = np.arange(len(x)) / RATE
        mod = (d + 0.002 * RATE * np.sin(2 * np.pi * 0.8 * t)).astype(int)
        idx = np.clip(np.arange(len(x)) - mod, 0, len(x) - 1)
        x = x + 0.12 * x[idx]  # a faint shimmer: the wand, but still a natural voice
        x = _reverb(x, 0.6, 0.15, seed=5)
    else:  # warm: dry voice, a touch of small room
        x = _reverb(x, 0.25, 0.08, seed=7)
    rms = np.sqrt(np.mean(x ** 2)) + 1e-9
    x = x * min(10 ** (-19 / 20) / rms, 0.89 / (np.max(np.abs(x)) + 1e-9))
    fade = min(len(x) // 10, int(0.02 * RATE))
    x[:fade] *= np.linspace(0, 1, fade)
    x[-fade:] *= np.linspace(1, 0, fade)
    return x


def write_wav(path, x):
    import wave
    data = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data.tobytes())


def main():
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    manifest = json.load(open(args[0], encoding="utf-8"))
    only = set(args[args.index("--only") + 1].split(",")) if "--only" in args else None
    force = "--force" in args
    refs = args[args.index("--refs") + 1] if "--refs" in args else ""
    language = manifest["language"]
    lang = LANG_CODES[language]
    out = os.path.join(os.path.dirname(os.path.abspath(args[0])), language)
    os.makedirs(out, exist_ok=True)

    from TTS.api import TTS
    os.environ.setdefault("COQUI_TOS_AGREED", "1")
    import torch
    tts = TTS("tts_models/multilingual/multi-dataset/xtts_v2").to("cuda" if torch.cuda.is_available() else "cpu")
    available = set(tts.speakers or [])

    def speaker_for(role):
        for name in VOICES[role][0]:
            if name in available:
                return name
        return sorted(available)[0]

    done = set()
    roles = {}
    meta = {}
    for line in manifest["lines"]:
        key = hashlib.md5(line["text"].encode("utf-8")).hexdigest()
        if key in done:
            continue
        done.add(key)
        role = role_of(line, manifest["map"])
        roles[key] = role
        meta[key] = {"role": role, "cell": line["cell"]}
        if only and role not in only:
            continue
        path = os.path.join(out, key + ".wav")
        if os.path.exists(path) and not force:
            continue
        say = speakable(line["text"], lang)
        if not re.search(r"\w", say):
            continue
        _, speed, kind = VOICES[role]
        import glob
        ref = sorted(glob.glob(os.path.join(refs, role + "_*.wav"))) if refs else []
        if ref:
            wav = tts.tts(text=say, speaker_wav=ref, language=lang, speed=speed * SPEED, split_sentences=True)
        else:
            wav = tts.tts(text=say, speaker=speaker_for(role), language=lang, speed=speed * SPEED,
                          split_sentences=True)
        write_wav(path, effect(np.asarray(wav, dtype=np.float64), kind))
        print(f"{role:9s} {'ref' if refs else speaker_for(role):18s} {say[:70]}", flush=True)
    # Who says each line and from which tile: characters are positioned and occluded live by the engine.
    json.dump(meta, open(os.path.join(out, manifest["map"] + "_voices.json"), "w"), indent=1)
    print(f"{len(done)} lines -> {out}")


if __name__ == "__main__":
    main()
