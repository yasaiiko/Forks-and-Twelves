class_name GameAudio
extends Node
## Music, ambience and sound effects from gamedata/sounds (tools/sounds.py + tools/audio_remaster.py).
## Remaster mode plays the 48 kHz "hd" versions through a dungeon reverb; classic mode plays the originals.

var sounds_dir := ""
var remaster := true
var table := {}
var index: Array = []
var _cache := {}
var _music: AudioStreamPlayer
var _ambient: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


func setup(dir: String, level_name: String, hd: bool) -> void:
	sounds_dir = dir
	map_name = level_name
	remaster = hd
	var idx = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("index.json")))
	if typeof(idx) != TYPE_ARRAY:
		push_warning("No sounds found in %s (run tools/sounds.py and tools/audio_remaster.py)" % dir)
		return
	index = idx
	table = JSON.parse_string(FileAccess.get_file_as_string("res://data/sounds.json"))
	_setup_buses()
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	_ambient = AudioStreamPlayer.new()
	_ambient.bus = "Ambient"
	add_child(_ambient)
	var music_id = table["music"].get(level_name)
	if music_id != null:
		level_track = int(music_id)
		if level_name == "map_menu":  # exploring is silent, as on the DS; music is for the title, ambushes and bosses
			_play_loop(_music, level_track)
		_music.set_meta("record", level_track)
	var amb = table["ambient"].get(level_name, table["ambient"]["default"])
	_play_loop(_ambient, int(amb))


func _setup_buses() -> void:
	for bus_name in ["Music", "Ambient", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus_name)
			AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), -6.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Ambient"), -10.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), -4.0)
	# The DS samples are mastered at full scale; several at once must not clip the output.
	if AudioServer.get_bus_effect_count(0) == 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -1.0
		limiter.pre_gain_db = -2.0
		AudioServer.add_bus_effect(0, limiter)
	if remaster:
		var sfx := AudioServer.get_bus_index("SFX")
		if AudioServer.get_bus_effect_count(sfx) == 0:
			var reverb := AudioEffectReverb.new()
			# A hint of stone, not an echo (the playtest found 0.65 room / 22 % wet too much).
			reverb.room_size = 0.4
			reverb.damping = 0.7
			reverb.wet = 0.09
			reverb.dry = 1.0
			AudioServer.add_bus_effect(sfx, reverb)


func stream(record: int) -> AudioStreamWAV:
	if _cache.has(record):
		return _cache[record]
	if record < 0 or record >= index.size():
		return null
	var entry: Dictionary = index[record]
	var rel: String = entry.get("hd", entry["file"]) if remaster else entry["file"]
	var s := AudioStreamWAV.load_from_file(sounds_dir.path_join(rel))
	_cache[record] = s
	return s


func _play_loop(player: AudioStreamPlayer, record: int) -> void:
	var s := stream(record)
	if s == null:
		return
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = int(s.get_length() * s.mix_rate)
	player.stream = s
	player.play()


## Picks the record actually played: groups (headers.bin variant lists) choose one variant at random, as the DS did.
func resolve(record: int) -> int:
	var groups: Dictionary = table.get("groups", {})
	var key := str(record)
	if groups.has(key):
		var v: Array = groups[key]
		return int(v[_rng.randi_range(0, v.size() - 1)])
	return record


## Original header volume (0x80 = full) as decibels; the remaster normalizes loudness, so this restores the mix.
func record_db(record: int) -> float:
	if record < 0 or record >= index.size():
		return 0.0
	var vol := float(index[record].get("volume", 128))
	return linear_to_db(clampf(vol / 128.0, 0.08, 1.0))


## Plays one record (after group resolution) with a little pitch and level variation so repeats don't sound
## identical. With a position the sound is 3D: attenuated with distance, panned and sent through the reverb.
func play_id(record: int, at = null, volume_db := 0.0, pitch_spread := 0.05) -> void:
	if record <= 0:
		return
	var head := record
	record = resolve(record)
	var s := stream(record)
	if s == null:
		return
	var db := volume_db + record_db(head) + (_rng.randf_range(-1.5, 0.5) if pitch_spread > 0.0 else 0.0)
	var pitch := _rng.randf_range(1.0 - pitch_spread, 1.0 + pitch_spread) if remaster else 1.0
	_spawn(s, at, db, pitch)


func _spawn(s: AudioStream, at, db: float, pitch: float) -> void:
	if at is Vector3 and get_tree().current_scene:
		var p := AudioStreamPlayer3D.new()
		p.stream = s
		p.bus = "SFX"
		p.volume_db = db
		p.pitch_scale = pitch
		# Never louder than the 2D sound: at 1 tile it plays at full level, then fades with distance. (A larger
		# unit size boosted adjacent sounds by up to +12 dB and the mix clipped: the crackling.)
		p.unit_size = 1.2
		p.max_db = 0.0
		p.max_distance = 40.0
		p.attenuation_filter_cutoff_hz = 6000.0
		p.position = at
		get_tree().current_scene.add_child(p)
		p.finished.connect(p.queue_free)
		p.play()
	else:
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.bus = "SFX"
		p.volume_db = db
		p.pitch_scale = pitch
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()

func _pick(ids: Array) -> int:
	return int(ids[_rng.randi_range(0, ids.size() - 1)]) if not ids.is_empty() else -1


## Plays a role from data/sounds.json. With a position, the sound is 3D (attenuated and panned).
func play(role: String, at = null, volume_db := 0.0) -> void:
	if table.is_empty() or not table["roles"].has(role):
		return
	var ids: Array = table["roles"][role]
	var choice = ids[_rng.randi_range(0, ids.size() - 1)] if not ids.is_empty() else -1
	if typeof(choice) == TYPE_STRING:
		_play_foley(str(choice), at, volume_db)
	else:
		play_id(int(choice), at, volume_db)


var _foley := {}


## Synthesized effects the DS never had (tools/foley.py): "foley/<name>" picks one of <name>_*.wav.
func _play_foley(ref: String, at, volume_db: float) -> void:
	var name := ref.get_file()
	if not _foley.has(name):
		var list: Array[AudioStreamWAV] = []
		var dir := sounds_dir.path_join(ref.get_base_dir())
		var d := DirAccess.open(dir)
		if d:
			for f in d.get_files():
				if f.begins_with(name + "_") and f.ends_with(".wav"):
					var w := AudioStreamWAV.load_from_file(dir.path_join(f))
					if w:
						list.append(w)
		_foley[name] = list
	var streams: Array = _foley[name]
	if streams.is_empty():
		return
	_spawn(streams[_rng.randi_range(0, streams.size() - 1)], at, volume_db - 3.0, _rng.randf_range(0.94, 1.06))


func has_role(role: String) -> bool:
	return not table.is_empty() and table["roles"].has(role)


## Weapon sounds from the original impact table: kind is miss, hit, hit_tough, hit_solid, fire or spin.
## Falls back to the sword (or to "fire" for ranged weapons) when a weapon has no such sound.
func play_weapon(weapon: String, kind: String, at = null) -> void:
	if table.is_empty():
		return
	var w: Dictionary = table.get("weapons", {}).get(weapon, table.get("weapons", {}).get("Sword", {}))
	var ids: Array = w.get(kind, w.get("fire", w.get("hit", [])))
	play_id(_pick(ids), at)


func play_spell(spell: String, at = null) -> void:
	if table.is_empty():
		return
	play_id(_pick(table.get("spells", {}).get(spell, [])), at)


## Monster voice from the per-family table: idle, alert, attack, attack_ranged, pain, death.
func play_monster(family: int, kind: String, at = null) -> bool:
	if table.is_empty():
		return false
	var m: Dictionary = table.get("monsters", {}).get(str(family), {})
	var ids: Array = m.get(kind, [])
	if ids.is_empty() and kind == "attack_ranged":
		ids = m.get("attack", [])
	if ids.is_empty():
		return false
	play_id(_pick(ids), at)
	return true


## The level's own music; scripts switch to others for ambushes and bosses.
var level_track := -1
var _calming: Tween


func on_level_track() -> bool:
	return _music == null or level_track < 0 or int(_music.get_meta("record", level_track)) == level_track


## The fight is over: its music fades out and the halls are silent again.
func calm_music() -> void:
	if on_level_track():
		return
	_music.set_meta("record", level_track)
	if _calming and _calming.is_valid():
		_calming.kill()
	_calming = create_tween()
	_calming.tween_property(_music, "volume_db", -40.0, 1.8)
	_calming.tween_callback(_music.stop)


## Plays a sound record directly (map scripts use record numbers). Music records replace the level music.
func play_record(record: int, at = null) -> void:
	if record >= 0 and record < index.size() and index[record].get("kind", "") == "music":
		if record == level_track:
			calm_music()
			return
		if _music and (_music.stream == null or _music.get_meta("record", -1) != record):
			if _calming and _calming.is_valid():
				_calming.kill()
			_music.volume_db = 0.0
			_play_loop(_music, record)
			_music.set_meta("record", record)
		return
	play_id(record, at)


var _loops := {}


## Looping effect (low-health heartbeat): start or stop by role.
func set_loop(role: String, on: bool) -> void:
	if on == _loops.has(role):
		return
	if not on:
		var old: AudioStreamPlayer = _loops[role]
		_loops.erase(role)
		old.queue_free()
		return
	if not has_role(role):
		return
	var rec := int(table["roles"][role][0])
	var src := stream(rec)
	if src == null:
		return
	var s: AudioStreamWAV = src.duplicate()
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = int(s.get_length() * s.mix_rate)
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = "SFX"
	p.volume_db = record_db(rec)
	add_child(p)
	p.play()
	_loops[role] = p


var _steps: Array[AudioStreamWAV] = []


## User-provided footsteps in gamedata/custom_sounds/footsteps win over the original ones.
func _load_steps() -> void:
	var dir := sounds_dir.get_base_dir().path_join("custom_sounds/footsteps")
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.to_lower().ends_with(".wav"):
			var s := AudioStreamWAV.load_from_file(dir.path_join(f))
			if s:
				_steps.append(s)
	if not _steps.is_empty():
		print("Footsteps: %d custom sounds from %s" % [_steps.size(), dir])


var _steps_loaded := false


## Footstep on a surface: "" stone, "alt" or "water" (the DS's three footstep sets).
func footstep(surface := "") -> void:
	if not _steps_loaded:
		_steps_loaded = true
		_load_steps()
	if _steps.is_empty():
		var role := "footstep" if surface == "" else "footstep_" + surface
		if not has_role(role):
			role = "footstep"
		play(role, null, 2.0)
		return
	var p := AudioStreamPlayer.new()
	p.stream = _steps[_rng.randi_range(0, _steps.size() - 1)]
	p.bus = "SFX"
	p.volume_db = -9.0
	p.pitch_scale = _rng.randf_range(0.93, 1.07)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


var _voice: AudioStreamPlayer
var _voice3d: AudioStreamPlayer3D
var _voice_meta := {}
var _voice_meta_lang := ""
var map_name := ""
## Set by main: tile -> world position of whoever speaks there, and "can the listener hear this point directly?".
var voice_source: Callable
var voice_clear: Callable
const UNPOSITIONED := ["narrator", "ellon"]  # the narrator and the wand in your hand speak "in your head"


func _load_voice_meta(language: String) -> void:
	if _voice_meta_lang == language:
		return
	_voice_meta_lang = language
	_voice_meta = {}
	var path := sounds_dir.get_base_dir().path_join("voices").path_join(language).path_join(map_name + "_voices.json")
	if FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(d) == TYPE_DICTIONARY:
			_voice_meta = d


func _ensure_voice_bus() -> void:
	if AudioServer.get_bus_index("Voice") == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "Voice")
		AudioServer.set_bus_send(i, "Master")


## Spoken dialog line (tools/voices.py): gamedata/voices/<language>/<md5 of the text>.wav. Characters sound from
## where they stand (3D) and are muffled through walls and closed doors; the narrator and Ellon are not positioned.
## Starting a line cuts the previous one; the music ducks while someone speaks. Returns the line's length in
## seconds (0 = no recording).
## Off by default since the level 1 playtest (the AI voices did not convince); --voices turns them back on.
var voices_enabled := false


func play_voice(text: String, language: String) -> float:
	stop_voice()
	if sounds_dir == "" or not voices_enabled:
		return 0.0
	var key := text.strip_edges().md5_text()
	var path := sounds_dir.get_base_dir().path_join("voices").path_join(language).path_join(key + ".wav")
	if not FileAccess.file_exists(path):
		return 0.0
	var s := AudioStreamWAV.load_from_file(path)
	if s == null:
		return 0.0
	_ensure_voice_bus()
	_load_voice_meta(language)
	var meta: Dictionary = _voice_meta.get(key, {})
	var role := str(meta.get("role", "narrator"))
	var cell_a: Array = meta.get("cell", [-1, -1])
	var cell := Vector2i(int(cell_a[0]), int(cell_a[1]))
	if role not in UNPOSITIONED and cell.x >= 0 and voice_source.is_valid() and get_tree().current_scene:
		if _voice3d == null:
			_voice3d = AudioStreamPlayer3D.new()
			_voice3d.bus = _world_voice_bus()
			_voice3d.unit_size = 3.0
			_voice3d.max_db = 14.0  # room for the make-up gain of muffled voices
			_voice3d.max_distance = 30.0
			_voice3d.attenuation_filter_cutoff_hz = 20500.0  # off: muffling is the VoiceWorld bus filter
			_voice3d.finished.connect(_unduck)
			get_tree().current_scene.add_child(_voice3d)
		_voice3d.position = voice_source.call(cell)
		_voice3d.stream = s
		_update_occlusion(true)
		_voice3d.play()
	else:
		if _voice == null:
			_voice = AudioStreamPlayer.new()
			_voice.bus = "Voice"
			add_child(_voice)
			_voice.finished.connect(_unduck)
		_voice.stream = s
		_voice.play()
	var m := AudioServer.get_bus_index("Music")
	if m >= 0:
		AudioServer.set_bus_volume_db(m, -14.0)
	return s.get_length()


## Characters speak through their own bus with a steep low-pass: through a wall or a closed door the cutoff drops
## to ~450 Hz (a voice behind cloth), and with distance the voice dulls gradually. Narrator and Ellon stay clear.
var _muffle: AudioEffectLowPassFilter
const MUFFLED_HZ := 450.0
const CLEAR_HZ := 18000.0


func _world_voice_bus() -> String:
	if AudioServer.get_bus_index("VoiceWorld") == -1:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, "VoiceWorld")
		AudioServer.set_bus_send(i, "Master")
		_muffle = AudioEffectLowPassFilter.new()
		_muffle.cutoff_hz = CLEAR_HZ
		_muffle.db = AudioEffectFilter.FILTER_24DB
		AudioServer.add_bus_effect(i, _muffle)
		AudioServer.set_bus_volume_db(i, 6.0)  # characters stand a few tiles away: level them with the narrator
	return "VoiceWorld"


func _update_occlusion(instant := false) -> void:
	if _voice3d == null or _muffle == null:
		return
	var target := CLEAR_HZ
	var gain := 0.0
	if voice_clear.is_valid() and not voice_clear.call(_voice3d.position):
		target = MUFFLED_HZ
		gain = 9.0  # make-up: the low-pass takes the voice's presence away, the words must still carry
	else:
		var listener := get_viewport().get_camera_3d()
		if listener:
			var d := listener.global_position.distance_to(_voice3d.position)  # tiles
			# Clear up close, dull and veiled further away: 18 kHz at 2 tiles, ~1.5 kHz at 9.
			var t := clampf((d - 2.0) / 7.0, 0.0, 1.0)
			target = exp(lerpf(log(CLEAR_HZ), log(1500.0), t))
	if instant:
		_muffle.cutoff_hz = target
		_voice3d.volume_db = gain
	else:
		_muffle.cutoff_hz = exp(lerpf(log(_muffle.cutoff_hz), log(target), 0.12))
		_voice3d.volume_db = lerpf(_voice3d.volume_db, gain, 0.12)


func _process(_delta: float) -> void:
	if _voice3d and _voice3d.playing:
		_update_occlusion()


func stop_voice() -> void:
	if _voice and _voice.playing:
		_voice.stop()
	if _voice3d and _voice3d.playing:
		_voice3d.stop()
	_unduck()


func _unduck() -> void:
	var m := AudioServer.get_bus_index("Music")
	if m >= 0:
		AudioServer.set_bus_volume_db(m, -6.0)
