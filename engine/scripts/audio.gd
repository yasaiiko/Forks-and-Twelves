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


func setup(dir: String, map_name: String, hd: bool) -> void:
	sounds_dir = dir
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
	var music_id = table["music"].get(map_name)
	if music_id != null:
		_play_loop(_music, int(music_id))
	var amb = table["ambient"].get(map_name, table["ambient"]["default"])
	_play_loop(_ambient, int(amb))


func _setup_buses() -> void:
	for bus_name in ["Music", "Ambient", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus_name)
			AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), -4.0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Ambient"), -8.0)
	if remaster:
		var sfx := AudioServer.get_bus_index("SFX")
		if AudioServer.get_bus_effect_count(sfx) == 0:
			var reverb := AudioEffectReverb.new()
			reverb.room_size = 0.65
			reverb.damping = 0.55
			reverb.wet = 0.22
			reverb.dry = 0.9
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


## Plays a role from data/sounds.json. With a position, the sound is 3D (attenuated and panned).
func play(role: String, at = null, volume_db := 0.0) -> void:
	if table.is_empty() or not table["roles"].has(role):
		return
	var ids: Array = table["roles"][role]
	var s := stream(int(ids[_rng.randi_range(0, ids.size() - 1)]))
	if s == null:
		return
	if at is Vector3:
		var p := AudioStreamPlayer3D.new()
		p.stream = s
		p.bus = "SFX"
		p.volume_db = volume_db
		p.unit_size = 3.0
		p.position = at
		get_tree().current_scene.add_child(p)
		p.finished.connect(p.queue_free)
		p.play()
	else:
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.bus = "SFX"
		p.volume_db = volume_db
		add_child(p)
		p.finished.connect(p.queue_free)
		p.play()


## Plays a sound record directly (map scripts use record numbers). Music records replace the level music.
func play_record(record: int) -> void:
	if record >= 0 and record < index.size() and index[record].get("kind", "") == "music":
		if _music and (_music.stream == null or _music.get_meta("record", -1) != record):
			_play_loop(_music, record)
			_music.set_meta("record", record)
		return
	var s := stream(record)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = "SFX"
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


var _steps: Array[AudioStreamWAV] = []


## Footsteps: user-provided WAVs in gamedata/custom_sounds/footsteps win over the synthesized ones.
func _load_steps() -> void:
	var base := sounds_dir.get_base_dir()
	for dir in [base.path_join("custom_sounds/footsteps"), sounds_dir.path_join("footsteps")]:
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for f in d.get_files():
			if f.to_lower().ends_with(".wav"):
				var s := AudioStreamWAV.load_from_file(dir.path_join(f))
				if s:
					_steps.append(s)
		if not _steps.is_empty():
			print("Footsteps: %d sounds from %s" % [_steps.size(), dir])
			return


func footstep() -> void:
	if _steps.is_empty():
		_load_steps()
	if _steps.is_empty():
		return
	var p := AudioStreamPlayer.new()
	p.stream = _steps[_rng.randi_range(0, _steps.size() - 1)]
	p.bus = "SFX"
	p.volume_db = -9.0
	p.pitch_scale = _rng.randf_range(0.93, 1.07)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()
