# Sounds

`sounds/headers.bin` + `sounds/data.bin`: 292 sounds, 12.5 minutes in total.

## `headers.bin`

`u32 count`, then 24-byte records:

| Offset | Type | Description |
|---|---|---|
| 0 | u8 | Flags (0x81 most sounds; 0xFF / 0x40 / 0x60… variants not decoded yet) |
| 4 | u16 | Volume (0x80 = full) |
| 6 | u16 | Sound id |
| 8 | 4 × u16 | Variant list: when non-zero, playing the record picks one of these at random (footsteps 90 → 91–93) |
| 16 | u32 | Sample rate: 11025 (274 sounds), 8000 (14), 16000 (4) |
| 20 | u32 | End offset in `data.bin` (start = previous end) |

## `data.bin`

Nintendo DS IMA-ADPCM blobs: `s16` initial sample, `u8` step index, padding byte, then 4-bit codes, low nibble
first. Contents: 12 music tracks (15–58 s: records 38, 136–146), 10 ambient loops (8 kHz, 4 s), 270 effects.

## Playback in the original

`playSound(channel, source_entity, sound, flags)` at ARM9 `0x02052F88` (138 call sites); `sound` is the record
index. `tools/sound_map.py` rebuilds `engine/data/sounds.json` from the tables below.

**Monster voices**: `getMonsterSound(entity, kind)` at `0x0202DD20` reads a table at `0x0206B35C`, 12 `u16` per
family (entity subtype, rows 0–21). Kinds: 0 idle (played within a short distance, "Playing idle sound %d at %d"),
1 alert, 4 melee attack, 5 ranged attack, 6 pain, 8 death (death clips are the longest).

**Player weapons** (impact switch at `0x0201E6A8`, by weapon index = entity subtype 1 `param`; columns: target
out of reach, tough target, normal target, solid object):

| Weapon | Sounds |
|---|---|
| 0 Wand | 249 (spell items 0x1C–0x1F: 251, 250, 252, 253) |
| 1 Sword | 233 miss, 234 tough, 231 hit, 232 solid |
| 2 Flaming Sword | 88, 89, 85, 86 |
| 3 Vorpal Sword | 247, 248, 247, 247 |
| 4–6 Crossbow, Heavy Crossbow, War Bow | 13 |
| 7 Phoenix Eggs | 157 |
| 8 Medusa Scroll | 196 |
| 9 Dragon's Breath | 60 |
| 10 War Hammer | 257 (258 for the charged spin) |

**Other call sites**:

| Sound | Context |
|---|---|
| 90 / 94 / 98 | Player step (`0x02015C04`): stone, alternative surface, flooded floor (groups 91–93, 95–97, 99–101) |
| 164, 165, 160, 176, 48 | Touching items (`0x02024B68`): generic, items 0–11, item 0x12, weapons, gold |
| 244, 12, 243 | Using items (`0x0203D5A0`): items 0–11 (potions), 12 (ale), 0x10–0x12 |
| 172 | Monster killed ("killed monster %d/%d", `0x02025E1C`); 115/117 objects |
| 73 | Low-health heartbeat loop (`0x0203C058`) |
| 175, 28 | Status effect ends (`0x02041A00`) |
| 82 | Stepping into a fire pit (`touchedFirePit`) |
| 228 | Switch on/off (`EV_SWITCHON`, `EV_SWITCHOFF`) |
| 197 | Secret found (`EV_AWARDSECRET`) |
| 119 | Crystal heal / secret award |
| 147 | Gold stolen (`EV_STEALGOLD`) |
| 102 | Knockback |
| 81 | Kai'Laria raise dead / heal; 185 raising a corpse ("raising %i at %d %d") |
| 216–219 | Menu |
| 146 | Title music, started by the start-up code (`0x0201B450`, looping) |

Scripts also play sounds (`EV_PLAYSOUND`), including the level music: the record played by the start-up script
(tile 0,0) is the level's track, and a level without one keeps the track that was playing (campaign order). Music
started by other tiles belongs to ambushes and bosses; the DS leaves it looping, the engine returns to the level's
track when the fight is over. The DS has no player pain cry; the engine uses the sword's flesh impact.
Effects the DS never had (shield block, stone grinding of doors and boulders) are synthesized by `tools/foley.py`.

## Remaster

`tools/sounds.py` decodes to WAV; `tools/audio_remaster.py` builds 48 kHz versions: declipping (cubic spline over
clipped runs), polyphase resampling, harmonic exciter to restore the treble lost at 8–11 kHz, spectral noise gate,
loudness normalization per kind with a soft limiter, and pseudo-stereo for music and ambience. Effects are sweetened
by what they are (from `sounds.json`): footsteps get a low body thump, weapon impacts a sub-bass punch and a little
saturation, misses an air whoosh; short edge fades remove ADPCM clicks (`--sweetened` rebuilds only those).

In game, effects are 3D-positioned (distance attenuation and high-cut), sent through a dungeon reverb, played at
the original header volume (the remaster normalizes loudness), and vary slightly in pitch and level each time.
