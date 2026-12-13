extends Node3D
## Entry point. Command line options (after `--`):
##   --data=<levels dir>      default: <repo>/gamedata/levels
##   --map=<map name>         default: map_m01
##   --tile=<row>,<col>       start tile (default: automatic)
##   --facing=<0..3>          start facing (default: longest open corridor)
##   --screenshot=<png path>  render a few frames, save a screenshot and quit
##   --classic                original DS look (no dynamic lights, unshaded)
##   --autoplay=<keys>        scripted actions before the screenshot (see _autoplay)
##   --seed=<n>               combat random seed

var options := {}
var player: GridPlayer
var hud: Label
var game_hud: Hud
var game: Game
var things: Node3D
var remaster := true
var torch_lights: Array[OmniLight3D] = []
var _anim_time := 0.0
var _flicker_time := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=", true, 1)
		options[kv[0]] = kv[1] if kv.size() > 1 else "true"
	_setup_input()

	var levels := str(options.get("data", ProjectSettings.globalize_path("res://").path_join("../gamedata/levels")))
	var map_name := str(options.get("map", "map_m01"))
	var loader := LevelLoader.new()
	remaster = not options.has("classic")
	loader.remaster = remaster
	var level := loader.load_level(levels.simplify_path(), map_name)
	if level == null:
		_fatal(loader.error)
		return
	add_child(level)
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
		lantern.light_energy = 2.2
		lantern.omni_range = 7.0
		lantern.omni_attenuation = 1.2
		lantern.position = Vector3(0.15, 0.1, 0)
		player.camera.add_child(lantern)

	hud = Label.new()
	hud.position = Vector2(12, 8)
	add_child(hud)
	game_hud = Hud.new()
	add_child(game_hud)
	game = Game.new()
	game.name = "Game"
	add_child(game)
	game.hud = game_hud
	game.setup(grid, player, loader.entities, int(options.get("seed", "1")))
	game._refresh_hud()
	game_hud.log_message("Pad: sticks move/turn, A or RT attack, Y or LT potion")
	game_hud.log_message("Keys: WASD move, Q/E turn, Space attack, H potion, F11 fullscreen, Esc quit")
	print("Loaded %s: %d triangles, %d sprites, %d props, start %s facing %d" % [
		map_name, loader.triangle_count, loader.sprite_count, loader.prop_count, start, facing])

	if options.has("autoplay"):
		await _autoplay(str(options["autoplay"]))
	if options.has("screenshot"):
		_screenshot(str(options["screenshot"]))


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("restart") and game and game.dead:
		get_tree().reload_current_scene()
	elif event.is_action_pressed("fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif event.is_action_pressed("quit"):
		get_tree().quit()


func _process(delta: float) -> void:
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

	if hud and player:
		hud.text = "%s  tile %s  facing %s  %d fps" % [
			options.get("map", "map_m01"), player.cell, "NESW"[player.facing], Engine.get_frames_per_second()]


func _setup_environment() -> void:
	var env := Environment.new()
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
		env.ambient_light_energy = 1.5
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 1.45
		env.ssao_enabled = true
		env.ssao_radius = 0.6
		env.ssao_intensity = 2.0
		env.glow_enabled = true
		env.glow_intensity = 0.6
		env.glow_bloom = 0.08
		env.glow_hdr_threshold = 0.9
		env.adjustment_enabled = true
		env.adjustment_saturation = 1.1
		env.adjustment_contrast = 1.08
		env.fog_depth_begin = 5.0
		env.fog_depth_end = 16.0
		env.fog_light_color = Color(0.03, 0.025, 0.02)
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)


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
		"use_potion": [[KEY_H], [JOY_BUTTON_Y]],
		"restart": [[KEY_R], [JOY_BUTTON_START]],
		"fullscreen": [[KEY_F11], []],
		"quit": [[KEY_ESCAPE], [JOY_BUTTON_BACK]],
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
	for action in sticks:
		var m := InputEventJoypadMotion.new()
		m.axis = sticks[action][0]
		m.axis_value = sticks[action][1]
		InputMap.action_set_deadzone(action, 0.5)
		InputMap.action_add_event(action, m)


## Scripted input for tests and captures: w s a d (move), q e (turn), x (attack), h (potion), . (wait a beat).
func _autoplay(keys: String) -> void:
	var map := {"w": "move_forward", "s": "move_back", "a": "strafe_left", "d": "strafe_right",
			"q": "turn_left", "e": "turn_right", "x": "attack", "h": "use_potion"}
	for k in keys:
		await get_tree().create_timer(0.3).timeout
		if map.has(k):
			player.request(map[k])
	await get_tree().create_timer(0.5).timeout
	print("Autoplay done: health %d, kills %d, gold %d, turn %d" % [game.health, game.kills, game.gold, game.turn])


func _screenshot(path: String) -> void:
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
