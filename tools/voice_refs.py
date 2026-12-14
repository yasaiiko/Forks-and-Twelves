"""Castilian (es-ES) reference voices for tools/voices.py: XTTS-v2 clones the timbre and accent of a short clip.

Downloads the Spanish-from-Spain Piper voices (rhasspy/piper-voices on Hugging Face, ~250 MB), has each read the
same neutral passage, measures its pitch, and gives every role its own clip (ROLES: speaker plus a pitch shift),
so no two characters sound alike (narrator low and steady, guard gruff and lowest, Nestri old, ghost hollow,
Ellon lighter). Writes <out>/<role>.wav and <out>/refs.json.

Usage (with the TTS Python): python tools/voice_refs.py <out_dir>     e.g. C:\\dev\\tts\\refs
"""
import json
import os
import sys
import wave

import numpy as np

VOICES = {  # Piper voice -> path in the Hugging Face repo
    "es_ES-davefx-medium": "es/es_ES/davefx/medium/",
    "es_ES-sharvard-medium": "es/es_ES/sharvard/medium/",
    "es_ES-carlfm-x_low": "es/es_ES/carlfm/x_low/",
    "es_ES-mls_10246-low": "es/es_ES/mls_10246/low/",
    "es_ES-mls_9972-low": "es/es_ES/mls_9972/low/",
}
PASSAGE = ("En las montañas del norte, bajo la piedra antigua, los enanos guardaron durante siglos sus forjas y "
           "sus secretos. Nadie recuerda ya cuándo empezó la guerra, pero todos saben que el fuego nunca se apagó. "
           "Escuchad con atención, porque el camino es largo y la noche, oscura.")
# Role -> (Piper voice, speaker, pitch shift in semitones). The es-ES set has three male voices (sharvard 0,
# davefx, carlfm: ~120 Hz); the others are female. Five male roles: each pair sharing a voice is set apart by
# pitch here and by its effect in voices.py (ghost: echo and tremor; Ellon: chorus).
ROLES = [("narrator", "es_ES-sharvard-medium", 0, -1.5), ("guard", "es_ES-davefx-medium", None, -3.0),
         ("nestri", "es_ES-carlfm-x_low", None, -1.0), ("ghost", "es_ES-sharvard-medium", 0, 2.5),
         ("ellon", "es_ES-carlfm-x_low", None, 3.0)]


def synth(voice_dir: str, name: str, speaker: int | None) -> tuple[np.ndarray, int]:
    try:
        from piper_tts import PiperVoice, SynthesisConfig
    except ImportError:
        from piper import PiperVoice, SynthesisConfig
    v = PiperVoice.load(os.path.join(voice_dir, name + ".onnx"))
    cfg = SynthesisConfig(speaker_id=speaker) if speaker is not None else None
    chunks = list(v.synthesize(PASSAGE, syn_config=cfg))
    audio = np.concatenate([c.audio_float_array for c in chunks])
    return audio, v.config.sample_rate


def f0(x: np.ndarray, sr: int) -> float:
    import librosa
    f, voiced, _ = librosa.pyin(x, fmin=60, fmax=400, sr=sr)
    f = f[voiced & ~np.isnan(f)]
    return float(np.median(f)) if len(f) else 0.0


def write(path: str, x: np.ndarray, sr: int) -> None:
    x = x / (np.max(np.abs(x)) + 1e-9) * 0.9
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes((x * 32767).astype(np.int16).tobytes())


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    from huggingface_hub import hf_hub_download
    import librosa
    voice_dir = os.path.join(out, "piper")
    for name, sub in VOICES.items():
        for ext in (".onnx", ".onnx.json"):
            hf_hub_download("rhasspy/piper-voices", sub + name + ext, local_dir=voice_dir)
        # hf_hub_download keeps the repo layout: flatten next to each other.
        src = os.path.join(voice_dir, sub, name)
        for ext in (".onnx", ".onnx.json"):
            if not os.path.exists(os.path.join(voice_dir, name + ext)):
                os.replace(src + ext, os.path.join(voice_dir, name + ext))
    candidates = []
    for name in VOICES:
        cfg = json.load(open(os.path.join(voice_dir, name + ".onnx.json"), encoding="utf-8"))
        speakers = list(range(cfg.get("num_speakers", 1))) if cfg.get("num_speakers", 1) > 1 else [None]
        for spk in speakers:
            x, sr = synth(voice_dir, name, spk)
            pitch = f0(x, sr)
            candidates.append({"voice": name, "speaker": spk, "f0": pitch, "audio": x, "sr": sr})
            print(f"{name} speaker {spk}: median pitch {pitch:.0f} Hz", flush=True)
    chosen = {}
    for role, voice, spk, shift in ROLES:
        pick = next(c for c in candidates if c["voice"] == voice and c["speaker"] == spk)
        chosen[role] = (pick, shift)
        y = librosa.effects.pitch_shift(pick["audio"], sr=pick["sr"], n_steps=shift)
        write(os.path.join(out, role + ".wav"), y, pick["sr"])
        print(f"{role:9s} <- {voice} speaker {spk} ({pick['f0']:.0f} Hz) shift {shift:+.1f}")
    json.dump({r: {"voice": c["voice"], "speaker": c["speaker"], "f0": round(c["f0"], 1), "shift": sh}
               for r, (c, sh) in chosen.items()},
              open(os.path.join(out, "refs.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
