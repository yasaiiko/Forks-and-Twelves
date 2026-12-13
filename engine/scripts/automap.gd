class_name Automap
extends Control
## The enchanted map: explored tiles (fog of war), seen walls, doors, exits and the player arrow.

const CELL := 16.0
const BG := Color(0.06, 0.045, 0.03, 0.88)
const FLOOR := Color(0.55, 0.45, 0.3)
const WALL := Color(0.25, 0.2, 0.14)
const DOOR := Color(0.85, 0.6, 0.25)
const EXIT := Color(0.45, 0.85, 1.0)
const PLAYER := Color(1.0, 0.9, 0.4)

var grid: Grid
var visited := {}
var exits := {}
var player_cell := Vector2i.ZERO
var player_facing := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var half := (CELL * 32 + 24) / 2.0
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 0.5
	anchor_bottom = 0.5
	offset_left = -half
	offset_right = half
	offset_top = -half
	offset_bottom = half
	visible = false


## Marks the player's tile and its neighbors as explored.
func explore(cell: Vector2i) -> void:
	for dr in range(-1, 2):
		for dc in range(-1, 2):
			visited[cell + Vector2i(dr, dc)] = true
	player_cell = cell
	if visible:
		queue_redraw()


func _draw() -> void:
	if grid == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.72, 0.55, 0.28), false, 2.0)
	var origin := Vector2(12, 12)
	for cell in visited:
		if cell.x < 0 or cell.y < 0 or cell.x >= grid.size or cell.y >= grid.size:
			continue
		var r := Rect2(origin + Vector2(cell.y, cell.x) * CELL, Vector2(CELL, CELL))
		var color := FLOOR if (grid.at(cell) & Grid.SOLID_BIT) == 0 else WALL
		if exits.has(cell):
			color = EXIT
		elif grid.closed_doors.has(cell):
			color = DOOR
		draw_rect(r.grow(-1), color)
	# Player arrow
	var c := origin + (Vector2(player_cell.y, player_cell.x) + Vector2(0.5, 0.5)) * CELL
	var dir: Vector2 = [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)][player_facing]
	var side := Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([c + dir * CELL * 0.45, c - dir * CELL * 0.3 + side * CELL * 0.3,
			c - dir * CELL * 0.3 - side * CELL * 0.3]), PLAYER)
