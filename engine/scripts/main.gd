extends Node3D
## Entry point. Command line options (after `--`):
##   --data=<levels dir>      default: <repo>/gamedata/levels
##   --map=<map name>         default: map_m01
##   --tile=<row>,<col>       start tile (default: automatic)
##   --facing=<0..3>          start facing (default: longest open corridor)
##   --screenshot=<png path>  render a few frames, save a screenshot and quit
##   --classic                original DS look (no dynamic lights, unshaded)
##   --camera=x,y,z,yaw,pitch[,fov]   captures from a free camera (tiles and degrees, yaw 0 = north), no HUD
##   --autoplay=<keys>        scripted actions before the screenshot (see _autoplay)
##   --log                    print every game message (automated checks)
##   --vm-pose=<name>         freeze the first-person weapon in a pose (wind, strike, guard) for captures
##   --seed=<n>               combat random seed
##   --quality=<low|medium|high|ultra>   graphics preset (default: high)
##   --benchmark              turn around for a few seconds, print the average FPS and quit

var options := {}
var player: GridPlayer
var hud: Label
var game_hud: Hud
var game: Game
var audio: GameAudio
var pause_menu: PauseMenu
var automap: Automap
var things: Node3D
var remaster := true
var quality := 2
var show_debug := false
var title_mode := false
var current_map := ""  # the level being played (save slots)
var torch_lights: Array[OmniLight3D] = []
var _anim_time := 0.0
var _flicker_time := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		options[kv[0]] = kv[1] if kv.size() > 1 else "true"
	_setup_input()
	if is_capture():
		# Tests and captures must not take the keyboard or mouse from whoever is using the computer.
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_MOUSE_PASSTHROUGH, true)
		var right := 0
		for i in DisplayServer.get_screen_count():
			var r := DisplayServer.screen_get_usable_rect(i)
			right = max(right, r.position.x + r.size.x)
		DisplayServer.window_set_position(Vector2i(right + 200, 0))  # beyond every monitor
		print("Capture window at %s (screens %d), no focus %s" % [DisplayServer.window_get_position(),
				DisplayServer.get_screen_count(), DisplayServer.window_get_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS)])

	var levels := str(options.get("data", ProjectSettings.globalize_path("res://").path_join("../gamedata/levels")))
	# --map loads one level directly (tests, captures). Otherwise: title screen, then the campaign.
	title_mode = false
	# --campaign starts a new game and --load=<slot> loads a save, skipping the title (tests, quick testing).
	if Session.in_title and options.has("load"):
		Session.load_slot(str(options["load"]))
	elif Session.in_title and options.has("campaign"):
		Session.new_campaign(0, str(options.get("hero", "")))
	var map_name := str(options.get("map", ""))
	if map_name == "":
		if Session.in_title:
			map_name = "map_menu"
			title_mode = true
		else:
			map_name = Session.current_map()
	var loader := LevelLoader.new()
	var cfg := PauseMenu.load_settings()
	remaster = not (options.has("classic") or bool(cfg.get_value("video", "classic", false)))
	quality = ["low", "medium", "high", "ultra"].find(str(options.get("quality", cfg.get_value("video", "quality", "high"))))
	if quality < 0:
		quality = 2
	loader.remaster = remaster
	loader.quality = quality
	loader.no_shadows = options.has("no-shadows")
	var level := loader.load_level(levels.simplify_path(), map_name)
	if level == null:
		_fatal(loader.error)
		return
	add_child(level)
	_apply_language(loader.data, map_name, cfg)
	_setup_environment()
	torch_lights = loader.lights

	var grid := loader.grid()
	var start := grid.default_spawn()
	var facing := grid.open_facing(start)
	var spawn = loader.spawn()
	if spawn != null:
		start = Vector2i(int(spawn["row"]), int(spawn["col"]))
		facing = int(spawn["facing"])
	if options.has("tile"):
		var p := str(options["tile"]).split(",")
		start = Vector2i(int(p[0]), int(p[1]))
	if options.has("facing"):
		facing = int(options["facing"])
	if not options.has("map") and not title_mode and Session.arrival_tile.x >= 0 and grid.is_walkable(Session.arrival_tile):
		start = Session.arrival_tile
		facing = Session.arrival_facing
	things = level.get_node("Things")
	player = GridPlayer.new()
	player.name = "Player"
	add_child(player)
	player.setup(grid, start, facing)
	player.camera.make_current()
	if remaster:
		# The player's own light: a warm lantern, like carrying a torch.
		var lantern := OmniLight3D.new()
		lantern.light_color = Color(1.0, 0.88, 0.72)
		lantern.light_energy = 1.0
		lantern.omni_range = 7.0
		lantern.omni_attenuation = 1.2
		lantern.position = Vector3(0.15, 0.1, 0)
		player.camera.add_child(lantern)
		player.camera.add_child(Fx.dust())

	hud = Label.new()
	hud.position = Vector2(12, 8)
	add_child(hud)
	game_hud = Hud.new()
	add_child(game_hud)
	game = Game.new()
	game.name = "Game"
	add_child(game)
	game.hud = game_hud
	var strings: Array = loader.data.get("strings", [])
	var area := ScriptVM.clean(strings[1]) if strings.size() > 1 and str(strings[1]) != "" else _level_title(map_name)
	game_hud.set_level_name(area)
	if not title_mode:
		Session.area_title = area
	audio = GameAudio.new()
	audio.name = "Audio"
	add_child(audio)
	audio.setup(levels.simplify_path().get_base_dir().path_join("sounds"), map_name, remaster)
	game.audio = audio
	audio.voices_enabled = options.has("voices")
	audio.voice_source = game.voice_source
	audio.voice_clear = game.voice_clear
	PauseMenu.apply_audio(cfg)
	GridPlayer.mouse_scale = float(cfg.get_value("input", "mouse", 0.35))
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.resumed.connect(func():
		if not title_mode:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED)
	pause_menu.save_requested.connect(_save_to)
	pause_menu.load_requested.connect(_load_from)
	pause_menu.quit_to_title.connect(func():
		get_tree().paused = false
		Session.in_title = true
		Session.next_map = ""
		get_tree().reload_current_scene())
	# --combat=classic|heavy overrides the setting (tests, captures).
	game.heavy_combat = str(options.get("combat", cfg.get_value("game", "combat", "heavy"))) == "heavy"
	game.techniques.hero = str(options.get("hero", Session.hero)) if game.heavy_combat else ""
	if player.viewmodel:
		player.viewmodel.pace = 1.5 if game.heavy_combat else 1.0
	game.setup(grid, player, loader.entities, int(options.get("seed", "1")))
	game_hud.target_provider = game.target_info
	game.echo_log = options.has("log")
	game.find_traps(loader.data.get("events", []), loader.data.get("doors", []), loader.data.get("commands", []))
	game.register_doors(loader.doors, loader.data.get("doors", []), loader.data.get("commands", []))
	if not options.has("map") and not title_mode:
		Session.restore(game)
		if Session.snapshot.is_empty() and not Session.just_loaded:
			Session.save()  # autosave at the start of a level (not when a save from mid-level is being loaded)
	game.level_cleared.connect(_on_level_cleared)
	game.level_name = Session.area_title if Session.area_title != "" else Session.level_title(map_name)
	game.cinematic_ended.connect(func():
		# The ghost of the intro has left: how to fight and what the keys do, once per campaign.
		if current_map == "map_m01" and not Session.fired_for("guide").has("seen"):
			Session.fired_for("guide")["seen"] = true
			while game_hud._dialog.visible:
				await get_tree().process_frame
			game_hud.show_guide(game))
	if Session.new_hero and game.heavy_combat and not title_mode:
		Session.new_hero = false
		game._say(UiText.msg("hint_" + game.techniques.hero))
	var vm := ScriptVM.new()
	vm.setup(loader.data, game)
	game.light_portals(vm)
	if options.has("dump-lines"):
		var f := FileAccess.open(str(options["dump-lines"]), FileAccess.WRITE)
		f.store_string(JSON.stringify({"map": map_name, "language": UiText.language, "lines": vm.voice_lines()}, " "))
		f.close()
		print("Voice lines written: ", options["dump-lines"])
		get_tree().quit()
		return
	vm.previous_map = Session.previous_map
	if not options.has("map"):
		vm.fired = Session.fired_for(map_name)
	vm.debug = options.has("debug-scripts")
	vm.change_map.connect(_on_change_map)
	game.scripts = vm
	if Session.arriving and not title_mode:
		var shade := _shade(Color.BLACK)
		create_tween().tween_property(shade, "color:a", 0.0, 0.8).set_delay(0.15)
	Session.arriving = false
	current_map = map_name
	if not Session.snapshot.is_empty() and not title_mode:
		game.apply_snapshot(Session.snapshot)
	Session.snapshot = {}
	vm.restore_levers()
	if not title_mode:
		Session.just_loaded = false
	automap = Automap.new()
	automap.grid = grid
	for cell in vm.events:
		for e in vm.events[cell]:
			for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
				if vm.commands[i]["name"] == "EV_CHANGEMAP":
					automap.exits[cell] = true
	game_hud.add_child(automap)
	automap.explore(start)
	player.acted.connect(func(): automap.explore(player.cell))
	player.paused = game_hud.dialog_open
	if not title_mode:
		# Tile (0, 0) is always solid: it holds the level's start-up script (the introduction in level 1).
		# Events on the start tile run too.
		# The start-up script (tile 0,0) triggers the level's opening events itself (EV_TRIGGER).
		if not options.has("no-intro"):
			vm.on_enter.call_deferred(Vector2i(0, 0))
	game._refresh_hud()
	if remaster and not title_mode:
		_glow = OmniLight3D.new()
		_glow.light_color = Color(1.0, 0.82, 0.6)
		_glow.light_energy = 0.7
		_glow.omni_range = 3.5
		_glow.omni_attenuation = 1.6
		_glow.shadow_enabled = false
		add_child(_glow)
	if title_mode:
		_enter_title()
	# The mouse is captured on the first click inside the window (see _unhandled_input), not at start.
	if not options.has("trailer"):  # recordings for videos: no control hints on screen
		game_hud.log_message(UiText.msg("hint_pad"))
		game_hud.log_message(UiText.msg("hint_keys"))
	print("Loaded %s: %d triangles, %d sprites, %d props, start %s facing %d" % [
		map_name, loader.triangle_count, loader.sprite_count, loader.prop_count, start, facing])

	if options.has("benchmark"):
		await _benchmark()
		return
	if options.has("smoke-exit"):
		await _smoke_exit(vm)
		return
	if options.has("autoplay"):
		await _autoplay(str(options["autoplay"]))
	if options.has("vm-pose") and player.viewmodel:
		player.viewmodel.hold_pose(str(options["vm-pose"]))
	if options.has("screenshot"):
		_screenshot(str(options["screenshot"]))
	elif options.has("autoplay"):
		get_tree().quit()  # scripted runs end by themselves


## Automated runs (captures, benchmarks, smoke tests) ignore real input.
func is_capture() -> bool:
	return options.has("screenshot") or options.has("benchmark") or options.has("smoke-exit") \
			or options.has("autoplay")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(event: InputEvent) -> void:
	if is_capture():
		get_viewport().set_input_as_handled()
		return
	# Click into the window to take the mouse (that click does not attack); Esc / pause gives it back.
	if not title_mode and event is InputEventMouseButton and event.pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not (pause_menu and pause_menu.visible):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


## Save anywhere (pause menu slots, F5 quick save) and load any save (pause menu, F9 quick load).
func _save_to(slot: String) -> void:
	if title_mode or game == null or game.dead or options.has("map"):
		return
	if game_hud.dialog_open():
		game_hud.log_message(UiText.msg("save_busy"))
		return
	if Session.save_slot(slot, game, current_map) and not Session.slot_info(slot).is_empty():
		game_hud.log_message(UiText.msg("saved_quick") if slot == "quick" else UiText.msg("saved", [slot]))
	else:
		game_hud.log_message(UiText.msg("save_failed"))


func _load_from(slot: String) -> void:
	if Session.load_slot(slot):
		get_tree().paused = false
		get_tree().reload_current_scene()
	elif game_hud:
		game_hud.log_message(UiText.msg("no_save"))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_F5, KEY_F9]:
		if event.keycode == KEY_F5:
			_save_to("quick")
		elif not title_mode or Session.slot_info("quick").size() > 0:
			_load_from("quick")
		get_viewport().set_input_as_handled()
		return
	if title_mode:
		return  # the main menu handles its own input
	if game_hud and game_hud.dialog_open() and (event.is_action_pressed("confirm") or event.is_action_pressed("attack")):
		game_hud.advance_dialog()
		get_viewport().set_input_as_handled()
	if event.is_action_pressed("restart") and game and game.dead:
		if not options.has("map"):
			Session.in_title = true
		get_tree().reload_current_scene()
	elif event.is_action_pressed("fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif event.is_action_pressed("next_spell") and game and not game.dead:
		game.cycle_spell()
	elif event.is_action_pressed("next_weapon") and game and not game.dead:
		game.cycle_weapon()
	elif game and not game.dead and (event.is_action_pressed("weapon_1") or event.is_action_pressed("weapon_2") \
			or event.is_action_pressed("weapon_3") or event.is_action_pressed("weapon_4")):
		for i in 4:
			if event.is_action_pressed("weapon_%d" % (i + 1)):
				game.select_weapon(i)
	elif event.is_action_pressed("map") and automap:
		automap.player_facing = player.facing
		automap.visible = not automap.visible
		automap.queue_redraw()
	elif event.is_action_pressed("scrolls") and game and not game.dead:
		game_hud.toggle_scrolls(game)
	elif event.is_action_pressed("guide") and game and not game.dead:
		game_hud.show_guide(game)
	elif event.is_action_pressed("inventory") and game:
		game_hud.toggle_tool_belt(game)
	elif event.is_action_pressed("debug"):
		show_debug = not show_debug
	elif (event.is_action_pressed("quit") or event.is_action_pressed("pause")) and pause_menu and not pause_menu.visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		pause_menu.open()


func _process(delta: float) -> void:
	if player and player.viewmodel and game_hud:
		player.viewmodel.talking = game_hud.party_speaking()
	if title_mode and player and not _title_path.is_empty():
		_title_fly(delta)
	_update_shadow_budget(delta)
	if game and player and player.camera:
		game.face_npcs(player.camera.global_position)
	if _glow and player and player.camera:
		_glow.global_position = player.camera.global_position + Vector3(0, -0.15, 0)
	# Torch flicker (remaster).
	_flicker_time += delta
	for i in torch_lights.size():
		var l := torch_lights[i]
		var b: float = l.get_meta("base_energy")
		l.light_energy = b * (0.88 + 0.08 * sin(_flicker_time * 9.0 + i * 1.7) + 0.05 * sin(_flicker_time * 23.0 + i))
	# Idle animation: cycle the first frames of every sprite (monsters breathe, torches flicker).
	_anim_time += delta
	if things and _anim_time >= 0.25:
		_anim_time = 0.0
		for sp in things.get_children():
			var n: int = sp.get_meta("idle_frames", 1)
			if n > 1 and not sp.has_meta("hold"):
				sp.frame = (sp.frame + 1) % n

	if game_hud and player:
		game_hud.set_facing(player.facing)
		if automap and automap.visible and automap.player_facing != player.facing:
			automap.player_facing = player.facing
			automap.queue_redraw()
	if hud and player:
		hud.visible = show_debug
		hud.text = "%s  tile %s  facing %s  %d fps" % [
			options.get("map", "map_m01"), player.cell, "NESW"[player.facing], Engine.get_frames_per_second()]


## Shadows are the costliest part of the lighting: only the SHADOW_BUDGET torches nearest the camera cast them
## (the ones you can tell); the rest still light the room. Re-chosen a few times a second.
var _shadow_timer := 0.0
## Ellon's faint gleam: a soft warm light that follows the player, so corridors far from any torch are dim, not void.
var _glow: OmniLight3D


func _update_shadow_budget(delta: float) -> void:
	_shadow_timer -= delta
	if _shadow_timer > 0.0 or torch_lights.is_empty() or quality < 1 or options.has("no-shadows"):
		return
	_shadow_timer = 0.25
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var at := cam.global_position
	var order := torch_lights.duplicate()
	order.sort_custom(func(a, b): return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	for i in order.size():
		var l: OmniLight3D = order[i]
		var want := i < LevelLoader.SHADOW_BUDGET and l.global_position.distance_to(at) < l.omni_range + 3.0
		if l.shadow_enabled != want:
			l.shadow_enabled = want


func _setup_environment() -> void:
	var env := Environment.new()
	_environment = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = Color.BLACK
	env.fog_depth_begin = 4.0
	env.fog_depth_end = 14.0
	if remaster:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.55, 0.5, 0.48)
		# Low ambient, bright torches, AgX tone mapping: lit stone reads clean and warm, unlit corners stay dark.
		env.ambient_light_energy = 0.32
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.25
		env.ssao_enabled = quality >= 1
		env.ssao_radius = 0.6
		env.ssao_intensity = 2.0
		env.glow_enabled = true
		env.glow_intensity = 0.6
		env.glow_bloom = 0.08
		env.glow_hdr_threshold = 0.9
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.05
		env.adjustment_contrast = 1.18
		env.fog_depth_begin = 5.0
		env.fog_depth_end = 16.0
		env.fog_light_color = Color(0.03, 0.025, 0.02)
		if options.has("no-ssao"):
			env.ssao_enabled = false
		if quality >= 2 and not options.has("no-vfog"):
			# Volumetric fog catches the torch light: visible halos and light shafts in the dust.
			env.volumetric_fog_enabled = true
			env.volumetric_fog_density = 0.016  # thin: halos round the torches without greying the walls
			env.volumetric_fog_albedo = Color(0.85, 0.8, 0.72)
			env.volumetric_fog_length = 10.0
			env.volumetric_fog_detail_spread = 2.0
			env.volumetric_fog_ambient_inject = 0.04
		if quality >= 3:
			env.sdfgi_enabled = true
			env.sdfgi_use_occlusion = true
			env.sdfgi_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# Integrated GPUs: half-resolution ambient occlusion and a coarser fog grid look the same at a fraction of the cost.
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 300.0)
	RenderingServer.environment_set_volumetric_fog_volume_size(48, 48)
	if options.has("scale"):
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		get_viewport().scaling_3d_scale = float(options["scale"])


func _setup_input() -> void:
	# action: [keyboard keys], [gamepad buttons]
	var binds := {
		"move_forward": [[KEY_W, KEY_UP], [JOY_BUTTON_DPAD_UP]],
		"move_back": [[KEY_S, KEY_DOWN], [JOY_BUTTON_DPAD_DOWN]],
		"strafe_left": [[KEY_A], [JOY_BUTTON_LEFT_SHOULDER]],
		"strafe_right": [[KEY_D], [JOY_BUTTON_RIGHT_SHOULDER]],
		"turn_left": [[KEY_Q, KEY_LEFT], [JOY_BUTTON_DPAD_LEFT]],
		"turn_right": [[KEY_E, KEY_RIGHT], [JOY_BUTTON_DPAD_RIGHT]],
		"attack": [[KEY_SPACE, KEY_F], [JOY_BUTTON_A]],
		"use_potion": [[KEY_H], []],
		"cast": [[KEY_G], [JOY_BUTTON_Y]],
		"technique": [[KEY_V, KEY_X], []],
		"next_spell": [[KEY_T], [JOY_BUTTON_LEFT_STICK]],
		"block": [[KEY_C, KEY_SHIFT], [JOY_BUTTON_X]],
		"wait": [[KEY_Z, KEY_PERIOD], [JOY_BUTTON_B]],
		"restart": [[KEY_R], [JOY_BUTTON_A]],
		"fullscreen": [[KEY_F11], []],
		"confirm": [[KEY_ENTER, KEY_KP_ENTER], [JOY_BUTTON_A]],
		"debug": [[KEY_F3], []],
		"quit": [[KEY_ESCAPE], []],
		"inventory": [[KEY_I, KEY_TAB], []],
		"scrolls": [[KEY_J], []],
		"guide": [[KEY_F1], []],
		"map": [[KEY_M], [JOY_BUTTON_BACK]],
		"pause": [[KEY_P], [JOY_BUTTON_START]],
		"next_weapon": [[KEY_R], [JOY_BUTTON_RIGHT_STICK]],
		"weapon_1": [[KEY_1], []],
		"weapon_2": [[KEY_2], []],
		"weapon_3": [[KEY_3], []],
		"weapon_4": [[KEY_4], []],
	}
	for action in binds:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in binds[action][0]:
			var k := InputEventKey.new()
			k.physical_keycode = key
			InputMap.action_add_event(action, k)
		for button in binds[action][1]:
			var b := InputEventJoypadButton.new()
			b.button_index = button
			InputMap.action_add_event(action, b)
	# Left stick: move/strafe; right stick: turn (Xbox and other XInput pads).
	var sticks := {
		"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
		"strafe_left": [JOY_AXIS_LEFT_X, -1.0], "strafe_right": [JOY_AXIS_LEFT_X, 1.0],
		"turn_left": [JOY_AXIS_RIGHT_X, -1.0], "turn_right": [JOY_AXIS_RIGHT_X, 1.0],
		"attack": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "use_potion": [JOY_AXIS_TRIGGER_LEFT, 1.0],
	}
	# Mouse: left attack, right block, middle cast, wheel changes spell.
	var mouse := {"attack": MOUSE_BUTTON_LEFT, "block": MOUSE_BUTTON_RIGHT, "cast": MOUSE_BUTTON_MIDDLE,
			"next_spell": MOUSE_BUTTON_WHEEL_UP, "technique": MOUSE_BUTTON_XBUTTON1}
	for action in mouse:
		var mb := InputEventMouseButton.new()
		mb.button_index = mouse[action]
		InputMap.action_add_event(action, mb)
	for action in sticks:
		var m := InputEventJoypadMotion.new()
		m.axis = sticks[action][0]
		m.axis_value = sticks[action][1]
		InputMap.action_set_deadzone(action, 0.5)
		InputMap.action_add_event(action, m)


## Test: walk into the level's first real exit and report where the script sends the player.
## Smoke test step: break a barricade / rubble in the way (as a player would), then walk forward.
func _smoke_step() -> void:
	var ahead := Grid.neighbor(player.cell, player.facing, 0)
	if game.breakables.has(ahead):
		game._break(ahead)
	player.request("move_forward")


func _smoke_exit(vm: ScriptVM) -> void:
	await get_tree().create_timer(0.5).timeout
	game_hud.hide_dialog()
	for cell in vm.events:
		for e in vm.events[cell]:
			for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
				if vm.commands[i]["name"] == "EV_CHANGEMAP":
					for f in 4:
						var from: Vector2i = cell - Grid.DIRS[f]
						# Enter in a direction the exit command accepts (its enter mask).
						if (int(vm.commands[i]["args"][4]) >> 4) & ScriptVM.DIR_BITS[f] == 0:
							continue
						if player.grid.is_walkable(from) and player.grid.can_step(from, f):
							player.cell = from
							player.facing = f
							player.position = Grid.cell_to_world(from, player.grid.floor_at(from) + GridPlayer.EYE_HEIGHT)
							# Exits are often behind a door: the first push opens it, the second walks in.
							_smoke_step()
							await get_tree().create_timer(0.9).timeout
							_smoke_step()
							await get_tree().create_timer(1.0).timeout
							print("Smoke exit: no level change triggered from ", from, " into ", cell, " walkable=",
									player.grid.is_walkable(cell), " occupied=", game.is_occupied(cell), " now at ", player.cell,
									" door=", player.grid.is_closed_door(cell), " busy=", player._busy, " dead=", player.dead, " queued=", player._queued)
							get_tree().quit(1)
							return
	# Exits triggered on leaving the tile (leave mask): stand on it and step out.
	for cell in vm.events:
		for e in vm.events[cell]:
			for i in range(int(e["start"]), int(e["start"]) + int(e["count"])):
				if vm.commands[i]["name"] != "EV_CHANGEMAP":
					continue
				for f in 4:
					if int(vm.commands[i]["args"][4]) & ScriptVM.DIR_BITS[f] == 0:
						continue
					if player.grid.is_closed_door(cell):
						game.locked.erase(cell)
						game.open_door(cell)  # exits are often doorways
					if player.grid.is_walkable(cell) and player.grid.is_walkable(cell + Grid.DIRS[f]) and not game.is_occupied(cell + Grid.DIRS[f]):
						player.cell = cell
						player.facing = f
						player.position = Grid.cell_to_world(cell, player.grid.floor_at(cell) + GridPlayer.EYE_HEIGHT)
						_smoke_step()
						await get_tree().create_timer(0.9).timeout
						_smoke_step()
						await get_tree().create_timer(1.0).timeout
						print("Smoke exit: leaving ", cell, " facing ", f, " did not change level; player at ", player.cell)
						get_tree().quit(1)
						return
	print("Smoke exit: level has no exit")
	get_tree().quit(1)


## Level exit from a map script: keep the player's state and arrive at the destination tile.
var _environment: Environment
var _leaving := false


## The way out, seen: first what the level took (once, going forward), then the stairs or the portal's fire.
func _leave_level(map_name: String) -> void:
	game_hud._script_waits += 1  # the player stays put
	await get_tree().create_timer(GridPlayer.STEP_TIME + 0.05).timeout
	var tally := Session.count_visit(current_map, game)
	var here := Session.CAMPAIGN.find(current_map)
	if here >= 0 and Session.CAMPAIGN.find(map_name) > here and not tally.has("done"):
		tally["done"] = true
		var secrets := 0
		for c in game.scripts.commands:
			if c["name"] == "EV_AWARDSECRET":
				secrets += 1
		_environment.adjustment_enabled = true  # the level turns grey behind the parchment, as on the DS
		var tw := create_tween()
		tw.tween_property(_environment, "adjustment_saturation", 0.05, 0.5)
		await game_hud.show_level_end(game.level_name, LevelEnd.rows(tally, secrets, game._monster_total), game)
		tw.kill()
		_environment.adjustment_saturation = 1.0
	var through_fire: bool = game.portals.has(player.cell)
	var shade := _shade(Color(1.0, 0.45, 0.12, 0.0) if through_fire else Color(0, 0, 0, 0))
	if player.viewmodel:
		player.viewmodel.visible = false
		player.viewmodel._layer.hide()
	if through_fire:
		if audio:
			audio.play("fire_pit")
		var burn := create_tween().set_parallel()
		burn.tween_property(player.camera, "fov", 115.0, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		burn.tween_property(shade, "color:a", 1.0, 0.8)
		burn.chain().tween_property(shade, "color", Color.BLACK, 0.35)
		await burn.finished
		return
	var path := _way_out()
	if options.has("log"):
		print("LOG: walks out over %d tiles, %.2f up or down" % [path.size() - 1, path[-1].y - path[0].y])
	var took := 0.62 * (path.size() - 1) + 0.5
	create_tween().tween_property(shade, "color:a", 1.0, took * 0.35).set_delay(took * 0.65)
	for i in range(1, path.size()):
		var ahead: Vector3 = path[i] - path[i - 1]
		var yaw := player.rotation.y + wrapf(atan2(-ahead.x, -ahead.z) - player.rotation.y, -PI, PI)
		var leg := create_tween().set_parallel()
		leg.tween_property(player, "position", path[i], 0.62)
		leg.tween_property(player, "rotation:y", yaw, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		leg.tween_property(player.camera, "rotation:x", clampf(ahead.y * 0.7, -0.4, 0.4), 0.45)
		leg.tween_property(player.camera, "v_offset", -0.03, 0.15).from(0.0)
		leg.tween_property(player.camera, "v_offset", 0.0, 0.16).set_delay(0.15)
		if audio:
			audio.footstep("")
		await leg.finished
	await get_tree().create_timer(maxf(0.0, took - 0.62 * (path.size() - 1))).timeout


## A colour over everything, for fades.
func _shade(color: Color) -> ColorRect:
	var layer := CanvasLayer.new()
	layer.layer = 50
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = color
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(shade)
	return shade


## Eye positions, tile by tile, down (or up) the stairs beyond the exit; straight on where there are none.
func _way_out() -> Array[Vector3]:
	var g: Grid = game.grid
	var best: Array = []
	var best_rise := 0.2
	var routes: Array = [[player.cell]]
	while not routes.is_empty():
		var route: Array = routes.pop_front()
		var at: Vector2i = route[-1]
		var rise := absf(g.floor_at(at) - g.floor_at(player.cell))
		if rise > best_rise + 0.05:
			best_rise = rise
			best = route
		if route.size() > 5:
			continue
		for dir in 4:
			var next: Vector2i = at + Grid.DIRS[dir]
			if next in route or next == player.last_cell or not g.can_step(at, dir) or absf(g.floor_at(next) - g.floor_at(at)) > 0.8:
				continue
			routes.append(route + [next])
	var out: Array[Vector3] = [player.position]
	for i in range(1, best.size()):
		out.append(g.stand_point(best[i], g.floor_at(best[i]) + GridPlayer.EYE_HEIGHT))
	if best.is_empty():
		var d: Vector2i = Grid.DIRS[player.last_move_dir]
		out.append(player.position + Vector3(d.y, 0, d.x) * 0.45)
	return out


func _on_change_map(map_name: String, tile: Vector2i, facing: int) -> void:
	if options.has("smoke-exit"):
		print("Smoke exit: %s -> %s tile %s facing %d" % [options.get("map", ""), map_name, tile, facing])
		get_tree().quit(0)
		return
	if options.has("map"):
		game_hud.show_banner("EXIT", "Leads to %s" % _level_title(map_name))
		return
	if _leaving:
		return
	_leaving = true
	await _leave_level(map_name)
	Session.arriving = true
	Session.store(game)
	Session.previous_map = Session.current_map()
	Session.next_map = map_name
	Session.arrival_tile = tile
	Session.arrival_facing = facing
	get_tree().reload_current_scene()


func _on_level_cleared() -> void:
	if options.has("map"):
		return
	if Session.has_next():
		game_hud.show_banner(UiText.msg("level_cleared"), UiText.msg("find_way"))
	else:
		game_hud.show_banner(UiText.msg("victory"), UiText.msg("victory_text"))


## Main menu: the camera glides down the colonnade of the original menu level into the hall where the game's
## creatures stand on display, pans over them, then fades and starts again; the menu (main_menu.gd, original
## MenuStrings) waits on top.
const MainMenu := preload("res://scripts/main_menu.gd")
const TITLE_FROM := Vector2(8.6, 16.5)   # (row, col): top of the colonnade
const TITLE_TO := Vector2(17.3, 16.5)    # its mouth, facing the hall
const TITLE_GLIDE := 20.0                # seconds down the colonnade
const TITLE_HOLD := 9.0                  # seconds panning over the hall
const TITLE_FADE := 1.2
var _title_path: Array[Vector3] = []
var _title_t := 0.0
var _title_fade: ColorRect
var menu: Control


func _enter_title() -> void:
	player.dead = true  # no movement input on the title screen
	game_hud.visible = false
	if player.viewmodel:  # no weapon in hand on the title screen
		player.viewmodel.queue_free()
		player.viewmodel = null
	# Doors of the menu level stand open (silently) so the camera's path is clear.
	for cell in game.doors:
		var node: Node3D = game.doors[cell]
		if node:
			node.position.y += 0.95
	var g := game.grid
	for p in [TITLE_FROM, TITLE_TO]:
		var cell := Vector2i(int(p.x), int(p.y))
		var y: float = (g.floor_at(cell) if g else 0.0) + GridPlayer.EYE_HEIGHT + 0.1
		_title_path.append(Vector3(p.y, y, p.x))
	_title_t = float(options.get("title-t", "0"))
	_title_fly(0.0)
	var layer := CanvasLayer.new()
	add_child(layer)
	_title_fade = ColorRect.new()
	_title_fade.color = Color(0, 0, 0, 0)
	_title_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_title_fade)
	menu = MainMenu.new()
	menu.audio = audio
	menu.can_continue = Session.has_save()
	if menu.can_continue:
		var last := Session.slot_info(Session.latest_slot())
		menu.continue_note = "%s, %s" % [last.get("title", ""), UiText.msg("lvl", [last.get("level", 1)])]
	layer.add_child(menu)
	menu.continue_game.connect(func():
		if Session.load_save():
			get_tree().reload_current_scene())
	menu.new_game.connect(func(d: int, hero: String):
		Session.new_campaign(d, hero)
		get_tree().reload_current_scene())
	menu.load_game.connect(func():
		pause_menu.open(true)
		pause_menu._open_slots(false))
	menu.options.connect(func():
		pause_menu.open(true))
	menu.quit_game.connect(func(): get_tree().quit())
	if options.has("menu-page"):
		match str(options["menu-page"]):
			"difficulty": menu.show_difficulty()
			"class": menu.show_class(0)
			"help": menu.items_call(2)
			"about": menu.items_call(3)
			"options": pause_menu.open(true)
			"load":
				pause_menu.open(true)
				pause_menu._open_slots(false)


## One take: glide (eased) down the colonnade, slow pan across the hall, fade to black, start over.
func _title_fly(delta: float) -> void:
	var total := TITLE_GLIDE + TITLE_HOLD
	_title_t = fmod(_title_t + delta, total)
	var glide := clampf(_title_t / TITLE_GLIDE, 0.0, 1.0)
	var eased := glide * glide * (3.0 - 2.0 * glide)
	player.position = _title_path[0].lerp(_title_path[1], eased)
	var yaw := PI  # facing south, down the colonnade
	var hold := clampf((_title_t - TITLE_GLIDE) / TITLE_HOLD, 0.0, 1.0)
	yaw += 0.12 * sin(_title_t * 0.35) * (1.0 - hold) + 0.55 * sin(hold * TAU * 0.5) * hold
	player.rotation.y = yaw
	if player.camera:
		player.camera.rotation.x = -0.04 + 0.025 * sin(_title_t * 0.5)
	if _title_fade:
		var a := 0.0
		if _title_t < TITLE_FADE:
			a = 1.0 - _title_t / TITLE_FADE
		elif _title_t > total - TITLE_FADE:
			a = (_title_t - (total - TITLE_FADE)) / TITLE_FADE
		_title_fade.color.a = clampf(a, 0.0, 1.0)


## Game texts in the chosen language (tools/strings.py -> gamedata/strings.json). Default: the OS language.
const LANG_BY_LOCALE := {"es": "Spanish", "de": "German", "fr": "French", "it": "Italian", "nl": "Dutch"}


func _apply_language(level: Dictionary, map_name: String, cfg: ConfigFile) -> void:
	var lang := str(options.get("lang", cfg.get_value("game", "language", LANG_BY_LOCALE.get(OS.get_locale_language(), "English"))))
	UiText.load_language(lang)
	var path := ProjectSettings.globalize_path("res://").path_join("../gamedata/strings.json").simplify_path()
	if lang == "English" or not FileAccess.file_exists(path):
		return
	var all = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(all) != TYPE_DICTIONARY:
		return
	var tables: Dictionary = all.get("tables", {})
	if tables.has(map_name) and tables[map_name].has(lang):
		# Already cleaned by tools/strings.py; re-mark '|' so ScriptVM.clean keeps them intact.
		level["strings"] = tables[map_name][lang].map(func(t): return str(t).replace("\n", "|"))
	if tables.has("WandChats") and tables["WandChats"].has(lang):
		level["wand_chats"] = tables["WandChats"][lang].map(func(t): return str(t).replace("\n", "|"))


func _level_title(map_name: String) -> String:
	return Session.level_title(map_name)


func _benchmark() -> void:
	await get_tree().create_timer(1.0).timeout
	var samples: Array[float] = []
	for i in 16:
		player.request("turn_right" if i % 4 != 3 else "move_forward")
		await get_tree().create_timer(0.4).timeout
		samples.append(Engine.get_frames_per_second())
	var avg := 0.0
	for v in samples:
		avg += v
	print("Benchmark quality=%d: avg %.1f fps, min %.1f" % [quality, avg / samples.size(), samples.min()])
	print("  samples: ", samples)
	get_tree().quit()


## Scripted input for tests and captures: w s a d (move), q e (turn), x (attack), h (potion), n (next dialog), i (tool belt),
## j (drink the Elven Ale), k (Gaya's store with 120 gold),
## . (wait a beat).
func _autoplay(keys: String) -> void:
	var map := {"w": "move_forward", "s": "move_back", "a": "strafe_left", "d": "strafe_right",
			"q": "turn_left", "e": "turn_right", "x": "attack", "h": "use_potion", "b": "block", "z": "wait",
			"g": "cast", "m": "map", "v": "technique", "t": "next_spell"}
	for k in keys:
		await get_tree().create_timer(0.3).timeout
		if k == "n" and game_hud and game_hud._guide.visible:
			print("Guide page %d: %s" % [game_hud._guide.page + 1, game_hud._guide.pages[game_hud._guide.page]["title"]])
			game_hud._guide.next()
		elif k == "n" and game_hud:
			game_hud.advance_dialog()
		elif k == "i" and game_hud:
			game_hud.toggle_tool_belt(game)
		elif k == "j" and game:
			game.use_item("Elven Ale")
		elif k == "k" and game_hud:
			game.gold += 120
			game_hud.open_store(game)
		elif k == "r" and game_hud and game_hud._rune_lock.visible:
			game_hud._rune_lock._close(true)  # solves an open rune lock (testing doors behind puzzles)
		elif k == "5":
			_save_to("1")
		elif k == "m" and automap:
			automap.visible = true
			automap.queue_redraw()
		elif k == "o":  # on from the level end screen
			if game_hud and game_hud._level_end.visible:
				print("Level end: ", game_hud._level_end._title, " ", game_hud._level_end._rows)
				game_hud._level_end.visible = false
				game_hud._level_end.closed.emit()
		elif k == "c":  # Continue on the main menu
			if menu:
				menu.continue_game.emit()
				return
		elif k == "p":  # save in slot 2 from the pause menu, as a click would
			pause_menu.open()
			pause_menu._open_slots(true)
			for b in pause_menu._slots.get_children():
				if b is Button and UiText.msg("slot_n", ["2"]) in b.text:
					b.pressed.emit()
					break
		elif k == "t":
			game.cycle_spell()
		elif map.has(k):
			player.request(map[k])
	await get_tree().create_timer(0.5).timeout
	print("Autoplay done: health %d, kills %d, gold %d, turn %d, at %s facing %d" % [game.health, game.kills, game.gold, game.turn, player.cell, player.facing])


func _screenshot(path: String) -> void:
	if options.has("camera"):
		var v := str(options["camera"]).split_floats(",")
		var cam := Camera3D.new()
		cam.position = Vector3(v[0], v[1], v[2])
		cam.rotation_degrees = Vector3(v[4], -v[3], 0)
		cam.fov = v[5] if v.size() > 5 else 70.0
		cam.near = 0.02
		add_child(cam)
		cam.make_current()
		if player:
			player.visible = false
			if player.viewmodel:
				player.viewmodel._layer.hide()
		for n in get_children():
			if n is CanvasLayer:
				n.visible = false
		for i in 40:
			await RenderingServer.frame_post_draw
	for i in 5:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("Screenshot saved: ", path)
	get_tree().quit()


func _fatal(message: String) -> void:
	push_error(message)
	var l := Label.new()
	l.text = message
	l.position = Vector2(20, 20)
	add_child(l)
	if options.has("screenshot"):
		get_tree().quit(1)
