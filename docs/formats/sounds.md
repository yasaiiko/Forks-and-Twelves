# Sounds

`sounds/headers.bin` + `sounds/data.bin`: 292 sounds, 12.5 minutes in total.

## `headers.bin`

`u32 count`, then 24-byte records:

| Offset | Type | Description |
|---|---|---|
| 0 | u8 | Flags (0x81 most sounds; 0xFF / 0x40 / 0x60… variants not decoded yet) |
| 4 | u16 | Volume (0x80 = full) |
| 6 | u16 | Sound id |
| 8 | 8 bytes | Unknown (non-zero for some 0xFF records: groups / random variations?) |
| 16 | u32 | Sample rate: 11025 (274 sounds), 8000 (14), 16000 (4) |
| 20 | u32 | End offset in `data.bin` (start = previous end) |

## `data.bin`

Nintendo DS IMA-ADPCM blobs: `s16` initial sample, `u8` step index, padding byte, then 4-bit codes, low nibble
first. Contents: 12 music tracks (15–58 s: records 38, 136–146), 10 ambient loops (8 kHz, 4 s), 270 effects.

## Playback in the original

`playSound(channel, source_entity, sound, flags)` at ARM9 `0x02052F88` (138 call sites). Identified so far:

| Sound | Context |
|---|---|
| 82 | Stepping into a fire pit (`touchedFirePit`) |
| 228 | Switch on/off (`EV_SWITCHON`, `EV_SWITCHOFF`) |
| 197 | Secret found (`EV_AWARDSECRET`) |
| 119 | Crystal heal / secret award |
| 147 | Gold stolen (`EV_STEALGOLD`) |
| 102 | Knockback |
| 81 | Kai'Laria raise dead / heal |
| 140 | Monster killed / health gained |
| 216–219 | Menu |

Scripts also play sounds (`EV_PLAYSOUND`), and monsters have idle sounds (`Playing idle sound %d at %d`).
The engine's role table (`engine/data/sounds.json`) completes the rest provisionally from call-site groups and
acoustic analysis.

## Remaster

`tools/sounds.py` decodes to WAV; `tools/audio_remaster.py` builds 48 kHz versions: declipping (cubic spline over
clipped runs), polyphase resampling, harmonic exciter to restore the treble lost at 8–11 kHz, spectral noise gate,
loudness normalization per kind with a soft limiter, and pseudo-stereo for music and ambience. In game, effects are
3D-positioned and sent through a dungeon reverb.
