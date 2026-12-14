"""Castilian reference voices for tools/voices.py, cloned from real people: XTTS-v2 copies the timbre and accent
of a few clean clips.

Source: VoxPopuli (facebook/voxpopuli on Hugging Face, CC0): speeches by Spanish members of the European
Parliament, studio microphones, mostly mature men from Spain. Only one row group of the Spanish validation split
is read (~460 MB, 36 male speakers). Every male speaker with enough speech is measured (pitch, timbre as MFCCs,
noise floor); the five roles get deep, clean voices chosen to be as different from each other as possible, and
each role's reference is its speaker's 3-4 cleanest clips (<out>/<role>_<n>.wav). No pitch shifting: real voices
only. Writes <out>/refs.json with what was chosen.

Usage (with the TTS Python): python tools/voice_refs.py <out_dir>     e.g. C:\\dev\\tts\\refs
"""
import io
import json
import os
import sys

import numpy as np

REPO = "datasets/facebook/voxpopuli/es/validation-00000-of-00001.parquet"
ROW_GROUP = 1
SR = 22050
ROLES = ["narrator", "guard", "nestri", "ghost", "ellon"]  # deepest first; Ellon the least deep, still a man's voice
MAX_F0 = 150.0  # Hz: mature male voices only (nothing high-pitched)


def load_clips():
    import pyarrow.parquet as pq
    from huggingface_hub import HfFileSystem
    import soundfile as sf
    import librosa
    p = pq.ParquetFile(HfFileSystem().open(REPO))
    t = p.read_row_group(ROW_GROUP, columns=["audio", "gender", "speaker_id"]).to_pydict()
    clips = {}
    for audio, gender, spk in zip(t["audio"], t["gender"], t["speaker_id"]):
        if gender != "male" or spk in (None, "None", ""):
            continue  # unidentified speakers are pooled under "None": not one voice
        x, sr = sf.read(io.BytesIO(audio["bytes"]), dtype="float32")
        if x.ndim > 1:
            x = x.mean(axis=1)
        if sr != SR:
            x = librosa.resample(x, orig_sr=sr, target_sr=SR)
        clips.setdefault(spk, []).append(x)
    return clips


def measure(x):
    import librosa
    f, voiced, _ = librosa.pyin(x, fmin=60, fmax=300, sr=SR, frame_length=2048)
    f = f[voiced & ~np.isnan(f)]
    rms = librosa.feature.rms(y=x)[0]
    snr = 20 * np.log10((np.percentile(rms, 95) + 1e-9) / (np.percentile(rms, 10) + 1e-9))
    mfcc = librosa.feature.mfcc(y=x, sr=SR, n_mfcc=13).mean(axis=1)
    return (float(np.median(f)) if len(f) > 20 else 0.0), float(snr), mfcc


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    import librosa
    import soundfile as sf
    clips = load_clips()
    speakers = []
    for spk, xs in clips.items():
        if sum(len(x) for x in xs) / SR < 25:
            continue
        rated = []
        for x in xs:
            if not 4 * SR <= len(x) <= 16 * SR:
                continue
            f0, snr, mfcc = measure(x)
            rated.append((snr, f0, mfcc, x))
        if len(rated) < 3:
            continue
        rated.sort(key=lambda r: -r[0])
        best = rated[:4]
        f0 = float(np.median([r[1] for r in best if r[1] > 0] or [0]))
        snr = float(np.mean([r[0] for r in best]))
        if not 0 < f0 <= MAX_F0 or snr < 25:
            continue
        speakers.append({"id": spk, "f0": f0, "snr": snr, "mfcc": np.mean([r[2] for r in best], axis=0),
                         "clips": [r[3] for r in best]})
        print(f"speaker {spk}: {f0:.0f} Hz, SNR {snr:.0f} dB, {len(rated)} usable clips", flush=True)
    if len(speakers) < len(ROLES):
        sys.exit("not enough clean male speakers")
    # Five voices as different as possible: start from the deepest, then always add the speaker farthest (timbre and
    # pitch) from those already chosen.
    feats = np.array([np.r_[s["mfcc"] / 10.0, s["f0"] / 10.0] for s in speakers])
    chosen = [int(np.argmin([s["f0"] for s in speakers]))]
    while len(chosen) < len(ROLES):
        d = np.min(np.linalg.norm(feats[:, None, :] - feats[None, chosen, :], axis=2), axis=1)
        d[chosen] = -1
        chosen.append(int(np.argmax(d)))
    picked = sorted((speakers[i] for i in chosen), key=lambda s: s["f0"])
    info = {}
    for role, s in zip(ROLES, picked):
        for n, x in enumerate(s["clips"]):
            x, _ = librosa.effects.trim(x, top_db=35)
            x = x / (np.max(np.abs(x)) + 1e-9) * 0.9
            sf.write(os.path.join(out, f"{role}_{n}.wav"), x, SR, subtype="PCM_16")
        info[role] = {"speaker": s["id"], "f0": round(s["f0"], 1), "snr": round(s["snr"], 1)}
        print(f"{role:9s} <- speaker {s['id']} ({s['f0']:.0f} Hz, SNR {s['snr']:.0f} dB)")
    json.dump(info, open(os.path.join(out, "refs.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
