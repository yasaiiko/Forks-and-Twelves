class_name GridPlayer
extends Node3D
## First-person grid movement: one tile per step, 90-degree turns, tweened, with one buffered input.
## Moving ends the turn (acted); turning is free, as in the original.

signal acted
signal attack_requested
signal item_requested
signal block_requested
signal wait_requested
signal door_bumped(cell: Vector2i)
signal cast_requested
signal technique_requested

## Optional occupancy test (monsters): Callable(Vector2i) -> bool.
var blocked: Callable
## Optional: while it returns true (a dialog is open) input is not handled here.
var paused: Callable
var dead := false
## Direction of the last step (0 N, 1 E, 2 S, 3 W) and the tile it left.
var last_move_dir := 0
var last_cell := Vector2i.ZERO

const EYE_HEIGHT := 0.5
const STEP_TIME := 0.16
const TURN_TIME := 0.14
## Free mouse look: yaw is continuous; the grid facing (movement, attacks) is the nearest cardinal direction.
const MOUSE_SENSITIVITY := 0.0025
## Multiplier from the pause menu (default 0.35).
static var mouse_scale := 0.35
const MAX_PITCH := 1.2

var grid: Grid
var cell := Vector2i.ZERO
var facing := 0
var camera: Camera3D
var viewmodel: Viewmodel

var _busy := false
var _queued := ""
var _held := false
var _hold_id := 0


func setup(level_grid: Grid, start: Vector2i, start_facing: int) -> void:
	grid = level_grid
	cell = start
	facing = start_facing
	position = grid.stand_point(cell, grid.floor_at(cell) + EYE_HEIGHT)
	rotation.y = Grid.facing_to_yaw(facing)
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.02
	camera.far = 64.0
	add_child(camera)
	viewmodel = Viewmodel.new()
	camera.add_child(viewmodel)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not dead:
		var k := MOUSE_SENSITIVITY * mouse_scale
		if viewmodel:
			viewmodel.add_sway(event.relative)
		rotation.y -= event.relative.x * k
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * k, -MAX_PITCH, MAX_PITCH)
		facing = facing_from_yaw(rotation.y)
		return
	if paused.is_valid() and paused.call():
		return
	for action in ["move_forward", "move_back", "strafe_left", "strafe_right", "turn_left", "turn_right",
			"attack", "use_potion", "block", "wait", "cast", "technique"]:
		if event.is_action_pressed(action, true):
			request(action)
			get_viewport().set_input_as_handled()
			return


func request(action: String) -> void:
	if dead:
		return
	if _busy or _held:
		_queued = action
		return
	match action:
		"attack": attack_requested.emit()
		"use_potion": item_requested.emit()
		"block": block_requested.emit()
		"wait": wait_requested.emit()
		"cast": cast_requested.emit()
		"technique": technique_requested.emit()
		"move_forward": _move(0)
		"strafe_right": _move(1)
		"move_back": _move(2)
		"strafe_left": _move(3)
		"turn_left": _turn(-1)
		"turn_right": _turn(1)


## Script teleport (EV_GOTO at the end of a cutscene): place the player on `to`, looking `new_facing`.
func teleport(to: Vector2i, new_facing: int) -> void:
	last_cell = cell
	cell = to
	facing = new_facing
	position = grid.stand_point(cell, grid.floor_at(cell) + EYE_HEIGHT)
	rotation.y = Grid.facing_to_yaw(facing)
	camera.rotation.x = 0.0


func _move(relative: int) -> void:
	var dest := grid.try_move(cell, facing, relative)
	if dest == cell:
		var ahead := Grid.neighbor(cell, facing, relative)
		if grid.is_closed_door(ahead):
			door_bumped.emit(ahead)
		_bump(relative)
		return
	if blocked.is_valid() and blocked.call(dest):
		_bump(relative)
		return
	last_move_dir = posmod(facing + relative, 4)
	last_cell = cell
	cell = dest
	if viewmodel:
		viewmodel.step()
	_animate("position", grid.stand_point(cell, grid.floor_at(cell) + EYE_HEIGHT), STEP_TIME)
	acted.emit()


## Melee attack: weapon swing plus a short forward lunge.
func swing() -> void:
	if viewmodel:
		viewmodel.swing()
	_bump(0)


## No input for a moment (the weight of a blow, the foe's answer); what is pressed meanwhile waits its turn.
func hold(seconds: float) -> void:
	_held = true
	_hold_id += 1
	var id := _hold_id
	get_tree().create_timer(seconds).timeout.connect(func():
		if id == _hold_id:
			_held = false
			if not _busy:
				_done())


## The view jerks when steel meets flesh.
func jolt(strength: float) -> void:
	if camera == null:
		return
	var tw := create_tween()
	tw.tween_property(camera, "fov", 70.0 - 2.2 * strength, 0.03)
	tw.parallel().tween_property(camera, "v_offset", -0.018 * strength, 0.03)
	tw.tween_property(camera, "fov", 70.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(camera, "v_offset", 0.0, 0.18)


## Camera shake when hit.
func hurt() -> void:
	if camera == null:
		return
	var tw := create_tween()
	for i in 4:
		tw.tween_property(camera, "h_offset", (0.04 if i % 2 == 0 else -0.04), 0.03)
	tw.tween_property(camera, "h_offset", 0.0, 0.03)


static func facing_from_yaw(yaw: float) -> int:
	return posmod(int(round(-yaw / (PI / 2.0))), 4)


func _turn(amount: int) -> void:
	# Snap to the next cardinal direction from wherever the mouse left the view.
	var target: float = roundf((rotation.y - amount * PI / 2.0) / (PI / 2.0)) * (PI / 2.0)
	facing = facing_from_yaw(target)
	_animate("rotation:y", target, TURN_TIME)


func _bump(relative: int) -> void:
	var dir: Vector2i = Grid.DIRS[posmod(facing + relative, 4)]
	var base := position
	var nudge := base + Vector3(dir.y, 0, dir.x) * 0.08
	_busy = true
	var tw := create_tween()
	tw.tween_property(self, "position", nudge, 0.05)
	tw.tween_property(self, "position", base, 0.08)
	tw.finished.connect(_done)


var _tween: Tween


## EV_ABORTMOVE: the tile refuses entry from this side; walk back to where the step started.
func bounce_back() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	cell = last_cell
	_animate("position", grid.stand_point(cell, grid.floor_at(cell) + EYE_HEIGHT), STEP_TIME)


func _animate(prop: String, value, time: float) -> void:
	_busy = true
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween = tw
	tw.tween_property(self, prop, value, time)
	tw.finished.connect(_done)


func _done() -> void:
	_busy = false
	rotation.y = wrapf(rotation.y, -PI, PI)
	if _queued != "" and not _held:
		var a: String = _queued
		_queued = ""
		request(a)
