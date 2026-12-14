"""Remasters extracted sounds to 48 kHz.

Usage: python tools/audio_remaster.py <sounds_dir> [--force] [--only 90,91,...]

Besides the generic chain (declip, resample, exciter, denoise, loudness), effects are sweetened by what they are,
using the roles in engine/data/sounds.json (tools/sound_map.py): footsteps get a low body thump, weapon impacts a
sub-bass punch and a little saturation, weapon misses a soft arm thump; a gentle low-pass removes ADPCM grain. The original sound stays on top: the layers
only restore weight that 11 kHz ADPCM could not carry.
"""
import os
import json
import numpy as np
from scipy import signal, interpolate, ndimage
import wave

# Constants
TARGET_RATE = 48000
SFX_LOUDNESS_TARGET = -18
MUSIC_LOUDNESS_TARGET = -20
AMBIENT_LOUDNESS_TARGET = -24

def load_wav(path):
    """Load a WAV file and convert to float64 numpy array."""
    with wave.open(path, 'rb') as wav:
        frames = wav.readframes(-1)
        samples_int16 = np.frombuffer(frames, dtype=np.int16)
        x = samples_int16.astype(np.float64) / 32768.0
        rate = wav.getframerate()
    return x, rate

def declip(x, threshold=0.95):
    """Rebuild clipped peaks: each run of >= 2 clipped samples becomes a cubic spline through 4 good samples
    on each side."""
    x = x.copy()
    mask = np.abs(x) >= threshold
    edges = np.diff(mask.astype(np.int8), prepend=0, append=0)
    starts, ends = np.where(edges == 1)[0], np.where(edges == -1)[0]
    for start, end in zip(starts, ends):
        if end - start < 2 or start < 4 or end + 4 > len(x):
            continue
        good = np.r_[start - 4:start, end:end + 4]
        if mask[good].any():
            continue
        cs = interpolate.CubicSpline(good, x[good])
        x[start:end] = cs(np.arange(start, end))
    return x


def resample(x, rate, target=TARGET_RATE):
    """Resample audio to the target rate."""
    gcd = np.gcd(rate, target)
    up = target // gcd
    down = rate // gcd
    return signal.resample_poly(x, up, down)

def excite(x, source_rate, amount):
    """Restore treble lost by low sample rate."""
    nyquist = source_rate / 2
    high_pass_freq = 0.35 * nyquist
    band_pass_low = 0.9 * nyquist
    band_pass_high = 16000
    
    sos = signal.butter(4, high_pass_freq, btype='high', fs=TARGET_RATE, output='sos')
    band = signal.sosfilt(sos, x)
    
    harmonics = np.tanh(4.0 * band)
    band_pass_sos = signal.butter(4, [band_pass_low, band_pass_high], btype='band', fs=TARGET_RATE, output='sos')
    harmonics = signal.sosfilt(band_pass_sos, harmonics)
    
    return x + amount * harmonics

def smooth_grain(x, source_rate):
    """Gentle low-pass just under the source Nyquist: removes the ADPCM quantization grain (heard as crackle and
    sand on headphones) without dulling the sound."""
    cutoff = min(0.82 * source_rate / 2, 9000)
    sos = signal.butter(2, cutoff, btype='low', fs=TARGET_RATE, output='sos')
    return signal.sosfiltfilt(sos, x)


def denoise(x, fs=TARGET_RATE):
    """Denoise audio using STFT."""
    f, t, Zxx = signal.stft(x, fs=fs, nperseg=2048)
    M = np.abs(Zxx)
    noise_floor = np.percentile(M, 10, axis=1)[:, np.newaxis]  # per frequency bin
    gain = np.clip((M - 1.2 * noise_floor) / (M + 1e-9), 0.4, 1.0)  # gentle: hard gating warbles
    gain = ndimage.uniform_filter1d(gain, size=5, axis=1)
    _, x_denoised = signal.istft(Zxx * gain, fs=fs, nperseg=2048)
    out = np.zeros(len(x))
    n = min(len(x), len(x_denoised))
    out[:n] = x_denoised[:n]
    return out

def loudness(x, kind):
    """Scale audio to target loudness and apply soft limiting."""
    if kind == 'sfx':
        target = SFX_LOUDNESS_TARGET
    elif kind == 'music':
        target = MUSIC_LOUDNESS_TARGET
    else:
        target = AMBIENT_LOUDNESS_TARGET
    
    rms = np.sqrt(np.mean(x**2))
    if rms < 1e-6:
        return x
    scale = 10**(target / 20) / rms
    peak = np.max(np.abs(x))
    scale = min(scale, 0.8 / peak)  # never drive the limiter: saturation on transients sounds like crackling
    x_scaled = x * scale
    
    y = 0.891 * np.tanh(x_scaled / 0.891)
    return y

def stereo(x):
    """Convert mono audio to stereo for music and ambient."""
    if len(x.shape) == 2:
        return x
    
    delay_samples = int(0.012 * TARGET_RATE)
    d = np.zeros_like(x)
    d[delay_samples:] = x[:-delay_samples]
    
    sos = signal.butter(2, 300, btype='high', fs=TARGET_RATE, output='sos')
    d = signal.sosfilt(sos, d)
    
    left = x + 0.35 * d
    right = x - 0.35 * d
    return np.vstack((left, right))

def _onset(x):
    """Sample index of the first transient (envelope crosses 30 % of its peak)."""
    env = np.abs(x)
    peak = env.max()
    if peak <= 0:
        return 0
    return int(np.argmax(env > 0.3 * peak))


def sweeten(x, category, seed=0):
    """Adds a synthesized layer under the original: 'step', 'impact' or 'swing'."""
    rng = np.random.default_rng(seed)
    n = len(x)
    if n == 0:
        return x
    peak = np.max(np.abs(x)) or 1.0
    start = _onset(x)
    t = np.arange(n - start) / TARGET_RATE
    layer = np.zeros(n)
    if category == 'step':
        f0 = rng.uniform(65, 85)
        thump = np.sin(2 * np.pi * (f0 * t - 25 * t * t)) * np.exp(-t * 32)
        layer[start:] = thump * 0.55 * peak
    elif category == 'impact':
        f0 = rng.uniform(55, 70)
        punch = np.sin(2 * np.pi * (f0 * t - 30 * t * t)) * np.exp(-t * 16)
        layer[start:] = punch * 0.6 * peak
    elif category == 'swing':
        # Air: a soft low thump of the arm, no noise (noise layers sounded sandy on top of ADPCM grain).
        f0 = rng.uniform(90, 120)
        layer[start:] = np.sin(2 * np.pi * f0 * t) * np.exp(-t * 28) * 0.25 * peak
    else:
        return x
    sos = signal.butter(2, 30, btype='high', fs=TARGET_RATE, output='sos')  # keep DC and rumble out
    return signal.sosfilt(sos, x + layer)


def edge_fades(x, ms=3):
    """Short fades at both ends remove the clicks ADPCM blobs start and end with."""
    k = min(len(x) // 4, int(TARGET_RATE * ms / 1000))
    if k > 1:
        x = x.copy()
        x[:k] *= np.linspace(0, 1, k)
        x[-k:] *= np.linspace(1, 0, k)
    return x


def categories(roles_path):
    """Record -> sweetening category from engine/data/sounds.json."""
    out = {}
    if not os.path.exists(roles_path):
        return out
    data = json.load(open(roles_path, encoding='utf-8'))
    groups = {int(k): v for k, v in data.get('groups', {}).items()}

    def expand(ids):
        res = []
        for i in ids:
            if isinstance(i, int):
                res += [i] + groups.get(i, [])
        return res
    for role in ('footstep', 'footstep_alt', 'footstep_water'):
        for r in expand(data['roles'].get(role, [])):
            out[r] = 'step'
    for w in data.get('weapons', {}).values():
        for kind, ids in w.items():
            cat = 'swing' if kind == 'miss' else 'impact' if kind.startswith('hit') or kind == 'spin' else None
            for r in expand(ids):
                if cat and r not in out:
                    out[r] = cat
    for role in ('breakable', 'kill', 'knockback', 'player_hurt'):
        for r in expand(data['roles'].get(role, [])):
            out.setdefault(r, 'impact')
    return out


def save_wav(path, x, fs=TARGET_RATE):
    """Save audio to a WAV file."""
    x_int16 = np.clip(x * 32768.0, -32768, 32767).astype(np.int16)
    if len(x.shape) == 2:
        x_int16 = x_int16.T.flatten()
    
    with wave.open(path, 'wb') as wav:
        wav.setnchannels(2 if len(x.shape) == 2 else 1)
        wav.setsampwidth(2)
        wav.setframerate(fs)
        wav.writeframes(x_int16.tobytes())

def remaster_one(entry, sounds_dir, category=None):
    """Remaster a single sound file."""
    path = os.path.join(sounds_dir, entry['file'])
    x, rate = load_wav(path)
    x = declip(x)
    x = resample(x, rate)
    
    if entry['kind'] == 'sfx':
        amount = 0.0  # exciting 11 kHz effects mostly amplified ADPCM grain (a sandy sound)
    elif entry['kind'] == 'music':
        amount = 0.12
    else:
        amount = 0.10
    
    x = excite(x, rate, amount)
    if entry['kind'] == 'sfx':
        x = smooth_grain(x, rate)
    x = denoise(x)
    if category:
        x = sweeten(x, category, entry['index'])
    x = loudness(x, entry['kind'])
    if entry['kind'] == 'sfx':
        x = edge_fades(x)
    
    if entry['kind'] in ['music', 'ambient']:
        x = stereo(x)
    
    output_path = os.path.join(sounds_dir, 'hd', f'snd_{entry["index"]:03d}.wav')
    save_wav(output_path, x)
    entry['hd'] = f'hd/snd_{entry["index"]:03d}.wav'

ROLES_JSON = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'engine', 'data', 'sounds.json')


def remaster_all(sounds_dir, force=False, only=None):
    """Remaster all sound files in the directory (or only the given record numbers, always rebuilt)."""
    cats = categories(ROLES_JSON)
    os.makedirs(os.path.join(sounds_dir, 'hd'), exist_ok=True)
    
    with open(os.path.join(sounds_dir, 'index.json'), 'r') as f:
        index_entries = json.load(f)
    
    for i, entry in enumerate(index_entries):
        output_path = os.path.join(sounds_dir, 'hd', f'snd_{entry["index"]:03d}.wav')
        selected = only is None or entry['index'] in only
        if not selected or (only is None and not force and os.path.exists(output_path)):
            if os.path.exists(output_path):
                entry['hd'] = f'hd/snd_{entry["index"]:03d}.wav'
            continue

        remaster_one(entry, sounds_dir, cats.get(entry['index']))
        
        if (i + 1) % 25 == 0:
            print(f"Processed {i + 1} files")
    
    with open(os.path.join(sounds_dir, 'index.json'), 'w') as f:
        json.dump(index_entries, f, indent=1)
    
    print(f"{len(index_entries)} sounds remastered -> {sounds_dir}/hd")

def main():
    """Main function to execute the audio remastering tool."""
    import sys
    args = sys.argv[1:]
    if not args:
        print("Usage: python tools/audio_remaster.py <sounds_dir> [--force] [--only 90,91,...|--sweetened]")
        sys.exit(1)
    sounds_dir = args[0]
    force = '--force' in args
    only = None
    if '--only' in args:
        only = {int(v) for v in args[args.index('--only') + 1].split(',')}
    if '--sweetened' in args:  # rebuild just the records that get a layer
        only = set(categories(ROLES_JSON))
    remaster_all(sounds_dir, force, only)

if __name__ == "__main__":
    main()
