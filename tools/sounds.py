"""Extracts the game's sounds (sounds/headers.bin + sounds/data.bin) to WAV files and a JSON index.

headers.bin: u32 count, then 24-byte records: u8 flags, u16 volume @4, u16 id @6, u32 sample rate @16,
u32 end offset in data.bin @20 (start = previous end). data.bin: Nintendo DS IMA-ADPCM blobs
(4-byte header: s16 initial sample, u8 step index; then 4-bit codes, low nibble first).

Usage: python tools/sounds.py <gamedata/data/sounds> <out_dir>
"""
import os
import struct
import json
import numpy as np
import wave

# Constants for IMA-ADPCM decoding
INDEX_TABLE = [-1, -1, -1, -1, 2, 4, 6, 8]
STEP = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]

def read_headers(path):
    """
    Reads the headers.bin file and returns a list of dictionaries with sound metadata.
    
    :param path: Path to the headers.bin file.
    :return: List of dictionaries with keys: index, id, flags, volume, rate, start, end.
    """
    with open(path, 'rb') as f:
        data = f.read()
        count = struct.unpack('<I', data[:4])[0]
        headers = []
        for i in range(count):
            offset = 4 + i * 24
            record = data[offset:offset+24]
            flags = record[0]
            volume, sound_id = struct.unpack_from('<HH', record, 4)
            sample_rate, end_offset = struct.unpack_from('<II', record, 16)
            start_offset = 0 if i == 0 else headers[i-1]['end']
            headers.append({
                'index': i,
                'id': sound_id,
                'flags': flags,
                'volume': volume,
                'rate': sample_rate,
                'start': start_offset,
                'end': end_offset
            })
    return headers

def decode_adpcm(blob):
    """
    Decodes a Nintendo DS IMA-ADPCM blob into a numpy int16 array.
    
    :param blob: Bytes object containing the IMA-ADPCM encoded data.
    :return: Numpy int16 array of decoded samples.
    """
    initial_sample = struct.unpack('<h', blob[0:2])[0]
    step_index = min(blob[2], 88)
    samples = []
    sample = initial_sample

    for byte in blob[4:]:
        nibbles = (byte & 0xF, byte >> 4)  # low nibble first
        for nibble in nibbles:
            step = STEP[step_index]
            diff = step >> 3
            if nibble & 1: diff += step >> 2
            if nibble & 2: diff += step >> 1
            if nibble & 4: diff += step
            sample = sample - diff if nibble & 8 else sample + diff
            sample = max(-32768, min(32767, sample))
            samples.append(sample)
            step_index = max(0, min(88, step_index + INDEX_TABLE[nibble & 7]))
    
    return np.array(samples, dtype=np.int16)

def write_wav(path, samples_int16, rate):
    """
    Writes a numpy int16 array of samples to a WAV file.
    
    :param path: Path to the output WAV file.
    :param samples_int16: Numpy int16 array of audio samples.
    :param rate: Sample rate of the audio.
    """
    with wave.open(path, 'wb') as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(rate)
        wav.writeframes(samples_int16.tobytes())

def extract(sounds_dir, out_dir):
    """
    Extracts sounds from the given directory and writes them to the output directory.
    
    :param sounds_dir: Directory containing headers.bin and data.bin.
    :param out_dir: Output directory where WAV files and index.json will be written.
    :return: List of index entries.
    """
    os.makedirs(os.path.join(out_dir, 'raw'), exist_ok=True)
    headers = read_headers(os.path.join(sounds_dir, 'headers.bin'))
    data = open(os.path.join(sounds_dir, 'data.bin'), 'rb').read()
    
    index_entries = []
    for header in headers:
        blob = data[header['start']:header['end']]
        samples = decode_adpcm(blob)
        duration = len(samples) / header['rate']
        
        kind = 'music' if duration > 6.0 else 'ambient' if header['rate'] == 8000 and duration >= 3.4 else 'sfx'
        wav_path = os.path.join(out_dir, 'raw', f'snd_{header["index"]:03d}.wav')
        write_wav(wav_path, samples, header['rate'])
        
        index_entry = {
            'index': header['index'],
            'id': header['id'],
            'flags': header['flags'],
            'volume': header['volume'],
            'rate': header['rate'],
            'duration': duration,
            'kind': kind,
            'file': f'raw/snd_{header["index"]:03d}.wav'
        }
        index_entries.append(index_entry)
    
    with open(os.path.join(out_dir, 'index.json'), 'w') as f:
        json.dump(index_entries, f, indent=1)
    
    return index_entries

def main():
    """
    Main function to execute the sound extraction tool.
    
    Usage: python tools/sounds.py <gamedata/data/sounds> <out_dir>
    """
    import sys
    if len(sys.argv) != 3:
        print("Usage: python tools/sounds.py <gamedata/data/sounds> <out_dir>")
        sys.exit(1)
    
    sounds_dir = sys.argv[1]
    out_dir = sys.argv[2]
    index_entries = extract(sounds_dir, out_dir)
    total_minutes = sum(entry['duration'] for entry in index_entries) / 60
    print(f"{len(index_entries)} sounds, {total_minutes:.1f} min -> {out_dir}")

if __name__ == "__main__":
    main()
