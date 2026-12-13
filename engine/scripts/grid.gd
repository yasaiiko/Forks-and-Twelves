class_name Grid
extends RefCounted
## Tile grid logic of a level. Pure data, no scene: unit-testable.
##
## Tiles are indexed [row][col]; row grows towards game +Y (south), col towards game +X (east).
## In Godot space a tile (row, col) is centered at (col + 0.5, *, row + 0.5).

const WALL := 5
## Tile values the player may enter. 0 = floor; 2 is still unidentified (doors?) and treated as open.
const WALKABLE: Array[int] = [0, 2]

## Facing: 0 north (-Z / game -Y), 1 east (+X), 2 south (+Z), 3 west (-X).
const DIRS: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1)]

var size: int
var tiles: PackedByteArray
## Floor height per tile in tiles (game units / 64).
var floor_height: PackedFloat32Array


func _init(values: Array = [], grid_size: int = 32, floors: Array = []) -> void:
	size = grid_size
	tiles = PackedByteArray()
	tiles.resize(size * size)
	floor_height = PackedFloat32Array()
	floor_height.resize(size * size)
	for i in min(values.size(), tiles.size()):
		tiles[i] = int(values[i])
	for i in min(floors.size(), floor_height.size()):
		floor_height[i] = float(floors[i]) / 64.0


func floor_at(cell: Vector2i) -> float:
	if cell.x < 0 or cell.y < 0 or cell.x >= size or cell.y >= size:
		return 0.0
	return floor_height[cell.x * size + cell.y]


func at(cell: Vector2i) -> int:
	if cell.x < 0 or cell.y < 0 or cell.x >= size or cell.y >= size:
		return WALL
	return tiles[cell.x * size + cell.y]


## Closed doors block a walkable tile until opened.
var closed_doors := {}


func is_walkable(cell: Vector2i) -> bool:
	return at(cell) in WALKABLE and not closed_doors.has(cell)


func is_closed_door(cell: Vector2i) -> bool:
	return closed_doors.has(cell)


static func turn(facing: int, amount: int) -> int:
	return posmod(facing + amount, 4)


## Target cell for a move relative to facing: forward 0, right 1, back 2, left 3.
static func neighbor(cell: Vector2i, facing: int, relative: int) -> Vector2i:
	return cell + DIRS[posmod(facing + relative, 4)]


## Returns the destination of a move, or the same cell when blocked.
func try_move(cell: Vector2i, facing: int, relative: int) -> Vector2i:
	var dest := neighbor(cell, facing, relative)
	return dest if is_walkable(dest) else cell


## Deterministic default spawn: the walkable tile with most walkable neighbors (ties: lowest index).
func default_spawn() -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_score := -1
	for r in size:
		for c in size:
			var cell := Vector2i(r, c)
			if not is_walkable(cell):
				continue
			var score := 0
			for d in DIRS:
				if is_walkable(cell + d):
					score += 1
			if score > best_score:
				best_score = score
				best = cell
	return best


## Facing that looks down the longest open corridor from a cell.
func open_facing(cell: Vector2i) -> int:
	var best := 0
	var best_len := -1
	for f in 4:
		var n := 0
		var c := cell + DIRS[f]
		while is_walkable(c) and n < size:
			n += 1
			c += DIRS[f]
		if n > best_len:
			best_len = n
			best = f
	return best


static func cell_to_world(cell: Vector2i, height: float) -> Vector3:
	return Vector3(cell.y + 0.5, height, cell.x + 0.5)


static func facing_to_yaw(facing: int) -> float:
	# Camera looks down -Z at yaw 0 (north); turning right (east) is a negative rotation about Y.
	return -facing * PI / 2.0
