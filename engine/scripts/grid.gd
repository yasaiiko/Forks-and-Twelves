class_name Grid
extends RefCounted
## Tile grid logic of a level. Pure data, no scene: unit-testable.
##
## Tiles are indexed [row][col]; row grows towards game +Y (south), col towards game +X (east).
## In Godot space a tile (row, col) is centered at (col + 0.5, *, row + 0.5).

const WALL := 5
## Tile value bit 2 (4) = solid. Values seen: 0 floor, 1 floor with objects, 2/3 special floor, 5/7 walls.
const SOLID_BIT := 4

## Facing: 0 north (-Z / game -Y), 1 east (+X), 2 south (+Z), 3 west (-X).
const DIRS: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1)]

var size: int
var tiles: PackedByteArray
## Floor height per tile in tiles (game units / 64).
var floor_height: PackedFloat32Array


## Per tile, directions whose step is blocked by a BSP line (bit i = DIRS[i]); see tools/collision.py.
var move_block := PackedByteArray()


## Where the player stands in tiles with a wall close to the centre (tools/collision.py stand_offsets): tile ->
## world offset, so the camera never presses into a chamfered corner.
var stand := {}


func stand_point(cell: Vector2i, height: float) -> Vector3:
	var p := Grid.cell_to_world(cell, height)
	var o: Vector2 = stand.get(cell, Vector2.ZERO)
	return p + Vector3(o.x, 0, o.y)


func _init(values: Array = [], grid_size: int = 32, floors: Array = [], blocks: Array = []) -> void:
	size = grid_size
	tiles = PackedByteArray()
	tiles.resize(size * size)
	floor_height = PackedFloat32Array()
	floor_height.resize(size * size)
	for i in min(values.size(), tiles.size()):
		tiles[i] = int(values[i])
	for i in min(floors.size(), floor_height.size()):
		floor_height[i] = float(floors[i]) / 64.0
	move_block.resize(size * size)
	for i in min(blocks.size(), move_block.size()):
		move_block[i] = int(blocks[i])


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
	return (at(cell) & SOLID_BIT) == 0 and not closed_doors.has(cell)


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
	if can_step(cell, posmod(facing + relative, 4)):
		return dest
	# Failsafe: never leave the player stuck. If no step out of this tile is allowed (reached by a teleport, an
	# arrival or an old save), let it walk to any open neighbour regardless of wall lines.
	if is_walkable(dest) and not _has_exit(cell):
		return dest
	return cell


func _has_exit(cell: Vector2i) -> bool:
	for d in 4:
		if can_step(cell, d):
			return true
	return false


## A step from `cell` toward direction `dir` (0 N, 1 E, 2 S, 3 W): open tile and no wall line in between.
func can_step(cell: Vector2i, dir: int) -> bool:
	var dest := cell + DIRS[dir]
	if not is_walkable(dest):
		return false
	if cell.x < 0 or cell.y < 0 or cell.x >= size or cell.y >= size:
		return true
	return (move_block[cell.x * size + cell.y] >> dir) & 1 == 0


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
