class_name GridPlayer
extends Node3D
## First-person grid movement: one tile per step, 90-degree turns, tweened, with one buffered input.

const EYE_HEIGHT := 0.5
const STEP_TIME := 0.16
const TURN_TIME := 0.14

var grid: Grid
var cell := Vector2i.ZERO
var facing := 0
var camera: Camera3D

var _busy := false
var _queued := ""


func setup(level_grid: Grid, start: Vector2i, start_facing: int) -> void:
	grid = level_grid
	cell = start
	facing = start_facing
	position = Grid.cell_to_world(cell, grid.floor_at(cell) + EYE_HEIGHT)
	rotation.y = Grid.facing_to_yaw(facing)
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.02
	camera.far = 64.0
	add_child(camera)


func _unhandled_input(event: InputEvent) -> void:
	for action in ["move_forward", "move_back", "strafe_left", "strafe_right", "turn_left", "turn_right"]:
		if event.is_action_pressed(action, true):
			request(action)
			get_viewport().set_input_as_handled()
			return


func request(action: String) -> void:
	if _busy:
		_queued = action
		return
	match action:
		"move_forward": _move(0)
		"strafe_right": _move(1)
		"move_back": _move(2)
		"strafe_left": _move(3)
		"turn_left": _turn(-1)
		"turn_right": _turn(1)


func _move(relative: int) -> void:
	var dest := grid.try_move(cell, facing, relative)
	if dest == cell:
		_bump(relative)
		return
	cell = dest
	_animate("position", Grid.cell_to_world(cell, grid.floor_at(cell) + EYE_HEIGHT), STEP_TIME)


func _turn(amount: int) -> void:
	facing = Grid.turn(facing, amount)
	# Rotate the short way from the current angle.
	_animate("rotation:y", rotation.y - amount * PI / 2.0, TURN_TIME)


func _bump(relative: int) -> void:
	var dir: Vector2i = Grid.DIRS[posmod(facing + relative, 4)]
	var base := position
	var nudge := base + Vector3(dir.y, 0, dir.x) * 0.08
	_busy = true
	var tw := create_tween()
	tw.tween_property(self, "position", nudge, 0.05)
	tw.tween_property(self, "position", base, 0.08)
	tw.finished.connect(_done)


func _animate(prop: String, value, time: float) -> void:
	_busy = true
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(self, prop, value, time)
	tw.finished.connect(_done)


func _done() -> void:
	_busy = false
	rotation.y = wrapf(rotation.y, -PI, PI)
	if _queued != "":
		var a: String = _queued
		_queued = ""
		request(a)
