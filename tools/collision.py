"""Line collision for tile moves (docs/formats/maps.md, "Collision").

The original does not stop at the tile grid: BSP lines inside walkable tiles (octagonal pillars, chamfered
corners, diagonal walls, counters around NPCs and riddle doors) also block. A move between two tiles is blocked
when a line crosses the segment joining the tile centres, and tiles with a diagonal wall next to their centre
cannot be entered (unless they are the only way through or hold a script event). Some columns exist only in the
3D geometry (no BSP line): a walkable tile whose centre is enclosed on all sides by tall vertical faces is closed
too (mesh_pillars). Lines with bit 3 of flag byte 2 do not block: they are
the frames of exits and doorways. Doors are left to the door logic.

Output per tile: 4-bit mask of blocked directions, bit i = engine direction i (0 N, 1 E, 2 S, 3 W).

Usage: python tools/collision.py <gamedata/data> <gamedata/levels>   (updates every level.json in place)
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import export_level  # noqa: E402

DIRS = ((-1, 0), (0, 1), (1, 0), (0, -1))  # (row, col) steps for engine directions N E S W
NON_BLOCKING_BIT = 8  # flag byte 2


def _orient(px, py, qx, qy, rx, ry):
    return (qx - px) * (ry - py) - (qy - py) * (rx - px)


def segments_cross(a, b, c, d) -> bool:
    """True when move a-b crosses line c-d. Touching only an end of the line does not count."""
    d1 = _orient(*c, *d, *a)
    d2 = _orient(*c, *d, *b)
    d3 = _orient(*a, *b, *c)
    d4 = _orient(*a, *b, *d)
    if d3 * d4 < 0 and (d1 * d2 < 0 or d1 == 0 or d2 == 0):
        return True
    return False


def blocking(line) -> bool:
    return not line["flags"][2] & NON_BLOCKING_BIT


def move_blocks(lines, tiles, door_ids, grid: int = 32, tile: int = 64, start=None, protect=frozenset()) -> list:
    walls = [((ln["x1"], ln["y1"]), (ln["x2"], ln["y2"])) for i, ln in enumerate(lines)
             if i not in door_ids and blocking(ln)]
    mask = [0] * (grid * grid)
    for r in range(grid):
        for c in range(grid):
            a = (c * tile + tile // 2, r * tile + tile // 2)
            for f, (dr, dc) in enumerate(DIRS):
                r2, c2 = r + dr, c + dc
                if not (0 <= r2 < grid and 0 <= c2 < grid):
                    continue
                b = (c2 * tile + tile // 2, r2 * tile + tile // 2)
                # Only lines near the move can cross it.
                lo_x, hi_x, lo_y, hi_y = min(a[0], b[0]), max(a[0], b[0]), min(a[1], b[1]), max(a[1], b[1])
                for p, q in walls:
                    if max(p[0], q[0]) < lo_x or min(p[0], q[0]) > hi_x or max(p[1], q[1]) < lo_y \
                            or min(p[1], q[1]) > hi_y:
                        continue
                    if segments_cross(a, b, p, q):
                        mask[r * grid + c] |= 1 << f
                        break
    if start is not None:
        _block_diagonal_tiles(mask, lines, tiles, door_ids, start, grid, tile, protect)
    return mask


DIAGONAL_REACH = 12  # only a diagonal through the middle of the tile closes it: beside a chamfered corner (22.6 units
                     # from the centre) you can stand, as in the original; stand_offsets keeps the camera off it


def _seg_dist(px, py, a, b) -> float:
    dx, dy = b[0] - a[0], b[1] - a[1]
    t = max(0.0, min(1.0, ((px - a[0]) * dx + (py - a[1]) * dy) / float(dx * dx + dy * dy)))
    return math.hypot(a[0] + t * dx - px, a[1] + t * dy - py)


def _reachable(mask, tiles, start, grid, extra=None) -> set:
    seen, todo = {start}, [start]
    while todo:
        r, c = todo.pop()
        for f, (dr, dc) in enumerate(DIRS):
            q = (r + dr, c + dc)
            if 0 <= q[0] < grid and 0 <= q[1] < grid and q not in seen and q != extra \
                    and not tiles[q[0] * grid + q[1]] & 4 and not mask[r * grid + c] >> f & 1:
                seen.add(q)
                todo.append(q)
    return seen


def _block_diagonal_tiles(mask, lines, tiles, door_ids, start, grid, tile, protect=frozenset()):
    """Open tiles whose centre is within DIAGONAL_REACH of a diagonal wall (chamfered corners, slanted walls)
    cannot be entered: standing there puts the view against the wall. A tile stays open only when closing it
    would cut off part of the level (some corridor bends are the only way through, as in the original)."""
    near = {}
    for i, ln in enumerate(lines):
        if i in door_ids or not blocking(ln) or ln["x1"] == ln["x2"] or ln["y1"] == ln["y2"]:
            continue
        a, b = (ln["x1"], ln["y1"]), (ln["x2"], ln["y2"])
        r0, r1 = int(min(a[1], b[1]) // tile) - 1, int(max(a[1], b[1]) // tile) + 1
        c0, c1 = int(min(a[0], b[0]) // tile) - 1, int(max(a[0], b[0]) // tile) + 1
        for r in range(max(r0, 0), min(r1, grid - 1) + 1):
            for c in range(max(c0, 0), min(c1, grid - 1) + 1):
                if tiles[r * grid + c] & 4 or (r, c) == start:
                    continue
                d = _seg_dist(c * tile + tile / 2, r * tile + tile / 2, a, b)
                if d < DIAGONAL_REACH:
                    near[(r, c)] = min(d, near.get((r, c), d))
    # Repeat until nothing changes: closing one tile can turn a tile kept open as "the only way" into a dead end.
    closed = set()
    changed = True
    while changed:
        changed = False
        for cell in sorted(near, key=lambda k: (near[k], k)):
            if cell in closed or cell in protect:
                continue
            before = _reachable(mask, tiles, start, grid)
            if cell not in before:
                continue
            after = _reachable(mask, tiles, start, grid, extra=cell)
            if len(after) < len(before) - 1:
                continue  # the only way through
            r, c = cell
            for f, (dr, dc) in enumerate(DIRS):
                r2, c2 = r - dr, c - dc  # the neighbour that steps into `cell` moving in direction f
                if 0 <= r2 < grid and 0 <= c2 < grid:
                    mask[r2 * grid + c2] |= 1 << f
            closed.add(cell)
            changed = True


def level_move_blocks(data_root: str, name: str, commands) -> list:
    with open(os.path.join(data_root, "maps", name + ".bsp"), "rb") as f:
        bsp = f.read()
    lines = export_level.read_lines(bsp)
    events, _ = export_level.read_scripts(bsp)
    return move_blocks(lines, export_level.read_tiles(bsp), set(export_level.door_lines(lines, commands)),
                       start=spawn_cell(bsp), protect=event_cells(events))


PILLAR_MIN_HEIGHT = 48   # game units (a tile is 64): taller than a step or a table
PILLAR_REACH = 20        # face centres within this distance of the tile centre (x and y)


def mesh_pillars(surfaces, tiles, grid: int = 32, tile: int = 64, protect=frozenset()) -> set:
    """Tiles holding a column drawn only in the level mesh: tall vertical faces near the centre that surround it
    in all 8 compass sectors."""
    sectors = {}
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            tri = [pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]]
            ux, uy, uz = (tri[1][k] - tri[0][k] for k in range(3))
            vx, vy, vz = (tri[2][k] - tri[0][k] for k in range(3))
            nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
            norm = math.sqrt(nx * nx + ny * ny + nz * nz)
            zs = [p[2] for p in tri]
            if norm == 0 or abs(nz) / norm > 0.3 or max(zs) - min(zs) < PILLAR_MIN_HEIGHT * 0.5:
                continue
            cx, cy = sum(p[0] for p in tri) / 3, sum(p[1] for p in tri) / 3
            c, r = int(cx // tile), int(cy // tile)
            if not (0 <= r < grid and 0 <= c < grid) or tiles[r * grid + c] & 4:
                continue
            dx, dy = cx - (c + 0.5) * tile, cy - (r + 0.5) * tile
            if abs(dx) >= PILLAR_REACH or abs(dy) >= PILLAR_REACH:
                continue
            entry = sectors.setdefault((r, c), [set(), 0.0])
            entry[0].add(int((math.degrees(math.atan2(dy, dx)) + 360) % 360 // 45))
            entry[1] = max(entry[1], max(zs) - min(zs))
    return {cell for cell, (secs, height) in sectors.items()
            if len(secs) == 8 and height >= PILLAR_MIN_HEIGHT and cell not in protect}


SLICE_HEIGHTS = (18.0, 26.0)  # where standing_blocks cuts the mesh: above steps, below hanging rock
SLICE_REACH = 28.0            # how far from the centre the cut still counts (a chamfered wall's middle is farther)
SLICE_SECTORS = 7             # of 8 compass sectors


def standing_blocks(surfaces, tiles, floors, grid: int = 32, tile: int = 64, protect=frozenset()) -> set:
    """Tiles with a column, boulder or stalagmite standing in them: the mesh is cut at body height and its outline
    there surrounds the centre. Rock hanging from the ceiling is not cut, so one walks under it (Dragon's Lair)."""
    sectors = {}
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            tri = [pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]]
            xs, ys, zs = [p[0] for p in tri], [p[1] for p in tri], [p[2] for p in tri]
            for r in range(int((min(ys) - SLICE_REACH) // tile), int((max(ys) + SLICE_REACH) // tile) + 1):
                for c in range(int((min(xs) - SLICE_REACH) // tile), int((max(xs) + SLICE_REACH) // tile) + 1):
                    if not (0 <= r < grid and 0 <= c < grid) or tiles[r * grid + c] & 4 or (r, c) in protect:
                        continue
                    ox, oy = (c + 0.5) * tile, (r + 0.5) * tile
                    for h in SLICE_HEIGHTS:
                        z = floors[r * grid + c] + h
                        if not min(zs) < z < max(zs):
                            continue
                        cut = []
                        for a, b in ((0, 1), (1, 2), (2, 0)):
                            if (zs[a] - z) * (zs[b] - z) < 0:
                                k = (z - zs[a]) / (zs[b] - zs[a])
                                cut.append((xs[a] + k * (xs[b] - xs[a]), ys[a] + k * (ys[b] - ys[a])))
                        if len(cut) != 2:
                            continue
                        for step in range(9):
                            dx = cut[0][0] + (cut[1][0] - cut[0][0]) * step / 8 - ox
                            dy = cut[0][1] + (cut[1][1] - cut[0][1]) * step / 8 - oy
                            if math.hypot(dx, dy) < SLICE_REACH:
                                sectors.setdefault((r, c, h), set()).add(
                                    int((math.degrees(math.atan2(dy, dx)) + 360) % 360 // 45))
    return {(r, c) for (r, c, _), found in sectors.items() if len(found) >= SLICE_SECTORS}


BODY_LOW, BODY_HIGH = 16.0, 44.0  # game units above the floor that a wall must cover to stop you


def item_cells(things) -> frozenset:
    """Tiles holding pick-ups (items, food): they must stay reachable, even on an altar or a ledge."""
    return frozenset((int(t["y"]) // 64, int(t["x"]) // 64) for t in things if t.get("kind") in ("item", "food"))


def mesh_wall_blocks(surfaces, tiles, floors, mask, grid: int = 32, tile: int = 64, protect=frozenset()) -> int:
    """Walls that exist only in the level mesh (brick blocks, half-tile pillars): a step between two walkable tiles is
    blocked when the line joining their centres crosses a vertical face that covers body height there. Steps,
    lintels and hanging decorations do not cover that band, so they never block. Returns the moves closed."""
    buckets = {}
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            tri = [pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]]
            ux, uy, uz = (tri[1][k] - tri[0][k] for k in range(3))
            vx, vy, vz = (tri[2][k] - tri[0][k] for k in range(3))
            nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
            norm = math.sqrt(nx * nx + ny * ny + nz * nz)
            if norm == 0 or abs(nz) / norm > 0.2:
                continue
            xs, ys = [p[0] for p in tri], [p[1] for p in tri]
            for r in range(int(min(ys) // tile) - 1, int(max(ys) // tile) + 2):
                for c in range(int(min(xs) // tile) - 1, int(max(xs) // tile) + 2):
                    buckets.setdefault((r, c), []).append(tri)
    closed = 0
    for r in range(grid):
        for c in range(grid):
            if tiles[r * grid + c] & 4:
                continue
            a = ((c + 0.5) * tile, (r + 0.5) * tile)
            for f, (dr, dc) in enumerate(DIRS):
                r2, c2 = r + dr, c + dc
                if not (0 <= r2 < grid and 0 <= c2 < grid) or tiles[r2 * grid + c2] & 4 or mask[r * grid + c] >> f & 1:
                    continue
                if (r, c) in protect or (r2, c2) in protect:
                    continue
                b = ((c2 + 0.5) * tile, (r2 + 0.5) * tile)
                floor = max(floors[r * grid + c], floors[r2 * grid + c2])
                seen = set()
                for tri in buckets.get((r, c), []) + buckets.get((r2, c2), []):
                    if id(tri) in seen:
                        continue
                    seen.add(id(tri))
                    if _covers_body(tri, a, b, floor):
                        mask[r * grid + c] |= 1 << f
                        closed += 1
                        break
    return closed


WALL_INSIDE = 12.0  # a tile whose centre is this close to a wall is inside the wall
WALL_TOP = 80.0     # a wall rises at least this far above the floor (more than a whole tile)
DYNAMIC_FLOORS = {"map_lava"}
MAX_STEP = 40.0     # tallest floor difference you can walk up or down (DS stairs rise 8-16 per tile)


HEADROOM = 40.0     # least clear height above a surface you can stand on


def _standable(surfaces, grid: int = 32, tile: int = 64) -> dict:
    """tile -> heights at its centre where one can stand: surfaces with clear space and something above them."""
    heights = {}
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            (x1, y1, z1), (x2, y2, z2), (x3, y3, z3) = pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]
            det = (y2 - y3) * (x1 - x3) + (x3 - x2) * (y1 - y3)
            if abs(det) < 1:
                continue
            for r in range(max(0, int(min(y1, y2, y3) // tile)), min(grid - 1, int(max(y1, y2, y3) // tile)) + 1):
                for c in range(max(0, int(min(x1, x2, x3) // tile)), min(grid - 1, int(max(x1, x2, x3) // tile)) + 1):
                    x, y = (c + 0.5) * tile + 0.3, (r + 0.5) * tile + 0.7  # just off the seams between triangles
                    u = ((y2 - y3) * (x - x3) + (x3 - x2) * (y - y3)) / det
                    v = ((y3 - y1) * (x - x3) + (x1 - x3) * (y - y3)) / det
                    if u >= 0 and v >= 0 and u + v <= 1:
                        heights.setdefault((r, c), set()).add(round(u * z1 + v * z2 + (1 - u - v) * z3, 2))
    out = {}
    for cell, zs in heights.items():
        zs = sorted(zs)
        out[cell] = [a for a, b in zip(zs, zs[1:]) if b - a >= HEADROOM]
    return out


def stacked_floors(surfaces, tiles, floors, mask, start, grid: int = 32) -> list:
    """The exported floor is the lowest surface of each tile, wrong where a stairwell passes under a gallery (level
    1's exit: you dropped below the floor, walled in). Walks the level from `start`; where the next tile's floor is
    out of reach but another surface there is a step away, that one is its floor. Returns the tiles changed."""
    standable = _standable(surfaces, grid)
    changed, seen, queue = [], {start}, [start]
    while queue:
        r, c = queue.pop(0)
        here = floors[r * grid + c]
        for f, (dr, dc) in enumerate(DIRS):
            n = (r + dr, c + dc)
            i = n[0] * grid + n[1]
            if n in seen or not (0 <= n[0] < grid and 0 <= n[1] < grid) or tiles[i] & 4 or mask[r * grid + c] >> f & 1:
                continue
            if abs(floors[i] - here) > MAX_STEP:
                near = [z for z in standable.get(n, []) if abs(z - here) <= MAX_STEP]
                if not near:
                    continue  # perhaps reached from another side
                best = min(near, key=lambda z: abs(z - here))
                changed.append((n, floors[i], best))
                floors[i] = best
            seen.add(n)
            queue.append(n)
    return changed


def step_blocks(tiles, floors, mask, start, protect=frozenset(), grid: int = 32) -> list:
    """No climbing onto blocks or dropping off ledges: moves between tiles whose floors differ by more than MAX_STEP
    are closed, except where that would cut off part of the level (some lifts and slopes are the way on)."""
    closed = []
    for r in range(grid):
        for c in range(grid):
            if tiles[r * grid + c] & 4:
                continue
            for f, (dr, dc) in enumerate(DIRS):
                r2, c2 = r + dr, c + dc
                if not (0 <= r2 < grid and 0 <= c2 < grid) or tiles[r2 * grid + c2] & 4 or mask[r * grid + c] >> f & 1:
                    continue
                if abs(floors[r * grid + c] - floors[r2 * grid + c2]) <= MAX_STEP:
                    continue
                if (r, c) in protect or (r2, c2) in protect:
                    continue
                reach = len(_reachable(mask, tiles, start, grid))
                mask[r * grid + c] |= 1 << f
                if len(_reachable(mask, tiles, start, grid)) < reach:
                    mask[r * grid + c] &= ~(1 << f)  # the only way on: keep it
                else:
                    closed.append(((r, c), (r2, c2)))
    return closed


def tiles_inside_walls(surfaces, tiles, floors, grid: int = 32, tile: int = 64, protect=frozenset()) -> set:
    """Walkable tiles whose centre (where the camera stands) is on a wall of the mesh: standing there puts you inside
    the bricks."""
    out = set()
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            tri = [pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]]
            ux, uy, uz = (tri[1][k] - tri[0][k] for k in range(3))
            vx, vy, vz = (tri[2][k] - tri[0][k] for k in range(3))
            nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
            norm = math.sqrt(nx * nx + ny * ny + nz * nz)
            if norm == 0 or abs(nz) / norm > 0.2:
                continue
            pts = [(t[0], t[1]) for t in tri]
            best, ends = -1.0, (pts[0], pts[1])
            for m in range(3):
                for n in range(m + 1, 3):
                    d = (pts[m][0] - pts[n][0]) ** 2 + (pts[m][1] - pts[n][1]) ** 2
                    if d > best:
                        best, ends = d, (pts[m], pts[n])
            zs = [t[2] for t in tri]
            cx, cy = sum(p[0] for p in pts) / 3, sum(p[1] for p in pts) / 3
            for r in range(int(cy // tile) - 1, int(cy // tile) + 2):
                for c in range(int(cx // tile) - 1, int(cx // tile) + 2):
                    if not (0 <= r < grid and 0 <= c < grid) or tiles[r * grid + c] & 4 or (r, c) in protect:
                        continue
                    f = floors[r * grid + c]
                    if min(zs) > f + BODY_LOW or max(zs) < f + BODY_HIGH:
                        continue
                    tall = max(zs) >= f + WALL_TOP  # rises above the head: a wall, not the side of a drop
                    d = _seg_dist((c + 0.5) * tile, (r + 0.5) * tile, ends[0], ends[1])
                    ang = abs(math.degrees(math.atan2(ends[1][1] - ends[0][1], ends[1][0] - ends[0][0]))) % 90
                    diagonal = 20 < ang < 70
                    # Like the BSP rule: a diagonal wall (corner chamfer) this near the centre, or any wall right
                    # on it, means standing there puts the camera in the stone.
                    if (tall and d < WALL_INSIDE) or (diagonal and d < DIAGONAL_REACH):
                        out.add((r, c))
    return out


STAND_CLEAR = 31.0  # where the camera stands, walls should be this far (a normal wall stands at 32)
STAND_MAX = 12.0    # never move the stand point more than this from the tile centre


def stand_offsets(surfaces, tiles, floors, grid: int = 32, tile: int = 64) -> dict:
    """Tiles that must stay walkable but have a wall close to their centre (a chamfered corner, a protruding block):
    the player stands a little away from it so the camera does not press into the stone. "row,col" -> [dx, dy]
    in game units."""
    near = {}
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            tri = [pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]]
            ux, uy, uz = (tri[1][k] - tri[0][k] for k in range(3))
            vx, vy, vz = (tri[2][k] - tri[0][k] for k in range(3))
            nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
            norm = math.sqrt(nx * nx + ny * ny + nz * nz)
            if norm == 0 or abs(nz) / norm > 0.2:
                continue
            pts = [(t[0], t[1]) for t in tri]
            zs = [t[2] for t in tri]
            cx, cy = sum(p[0] for p in pts) / 3, sum(p[1] for p in pts) / 3
            for r in range(int(cy // tile) - 1, int(cy // tile) + 2):
                for c in range(int(cx // tile) - 1, int(cx // tile) + 2):
                    if not (0 <= r < grid and 0 <= c < grid) or tiles[r * grid + c] & 4:
                        continue
                    f = floors[r * grid + c]
                    if min(zs) > f + BODY_LOW or max(zs) < f + BODY_HIGH:
                        continue
                    ox, oy = (c + 0.5) * tile, (r + 0.5) * tile
                    for m in range(3):
                        a, b = pts[m], pts[(m + 1) % 3]
                        dx, dy = b[0] - a[0], b[1] - a[1]
                        ll = dx * dx + dy * dy
                        if ll < 1:
                            continue
                        t = max(0.0, min(1.0, ((ox - a[0]) * dx + (oy - a[1]) * dy) / ll))
                        px, py = a[0] + t * dx, a[1] + t * dy
                        d = math.hypot(ox - px, oy - py)
                        if 0.5 < d < STAND_CLEAR:
                            near.setdefault((r, c), []).append((ox - px, oy - py, d))
    out = {}
    for (r, c), pushes in near.items():
        # One push per face (a face is split in triangles: keep the strongest per direction), summed.
        best = {}
        for px, py, d in pushes:
            key = (round(px / d, 2), round(py / d, 2))
            best[key] = max(best.get(key, 0.0), STAND_CLEAR - d)
        sx = sum(k[0] * v for k, v in best.items())
        sy = sum(k[1] * v for k, v in best.items())
        k = math.hypot(sx, sy)
        if k < 2.0:
            continue
        if k > STAND_MAX:
            sx, sy = sx / k * STAND_MAX, sy / k * STAND_MAX
        out[f"{r},{c}"] = [round(sx, 1), round(sy, 1)]
    return out


def wall_crossings(surfaces, tiles, floors, mask, stand, start, matters=frozenset(), grid: int = 32, tile: int = 64) -> tuple:
    """No step may cross a wall of the mesh on the way from one stand point to the next. A chamfered corner ends exactly
    at the middle of the tile's edge, where the plain line test (touching an end does not count) lets you slip
    behind it and out of the map. A step stays open only where closing it would cut off a tile in `matters` (exits,
    events, pick-ups). Returns (closed, kept)."""
    buckets = {}
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            tri = [pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]]
            ux, uy, uz = (tri[1][k] - tri[0][k] for k in range(3))
            vx, vy, vz = (tri[2][k] - tri[0][k] for k in range(3))
            nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
            norm = math.sqrt(nx * nx + ny * ny + nz * nz)
            if norm == 0 or abs(nz) / norm > 0.2:
                continue
            xs, ys, zs = [p[0] for p in tri], [p[1] for p in tri], [p[2] for p in tri]
            a, b = max(((p, q) for p in tri for q in tri), key=lambda e: (e[0][0] - e[1][0]) ** 2 + (e[0][1] - e[1][1]) ** 2)
            if math.hypot(a[0] - b[0], a[1] - b[1]) < 2:
                continue
            wall = ((a[0], a[1]), (b[0], b[1]), min(zs), max(zs))
            for r in range(int(min(ys) // tile) - 1, int(max(ys) // tile) + 2):
                for c in range(int(min(xs) // tile) - 1, int(max(xs) // tile) + 2):
                    buckets.setdefault((r, c), []).append(wall)

    def point(r, c):
        dx, dy = stand.get(f"{r},{c}", (0, 0))
        return (c + 0.5) * tile + dx, (r + 0.5) * tile + dy

    closed, kept = [], []
    for r in range(grid):
        for c in range(grid):
            if tiles[r * grid + c] & 4:
                continue
            for f in (1, 2):
                r2, c2 = r + DIRS[f][0], c + DIRS[f][1]
                if r2 >= grid or c2 >= grid or tiles[r2 * grid + c2] & 4:
                    continue
                back = (f + 2) % 4
                if mask[r * grid + c] >> f & 1 and mask[r2 * grid + c2] >> back & 1:
                    continue
                floor = max(floors[r * grid + c], floors[r2 * grid + c2])
                p, q = point(r, c), point(r2, c2)
                depth = 0.0  # how far from its nearer end each crossed wall is crossed: small = only grazes a corner
                for a, b, lo, hi in buckets.get((r, c), []) + buckets.get((r2, c2), []):
                    if lo <= floor + BODY_LOW and hi >= floor + BODY_HIGH and segments_cross(p, q, a, b):
                        da, db = abs(_orient(*p, *q, *a)), abs(_orient(*p, *q, *b))
                        depth = max(depth, min(da, db) / (da + db) * math.hypot(a[0] - b[0], a[1] - b[1]), 0.01)
                if depth > 0:
                    closed.append((r, c, f, r2, c2, back, round(depth, 1)))
                    mask[r * grid + c] |= 1 << f
                    mask[r2 * grid + c2] |= 1 << back
    # Put back what is needed to reach everything that matters.
    closed.sort(key=lambda step: step[6])

    def toggle(step, open_it):
        r, c, f, r2, c2, back, _ = step
        for i, bit in ((r * grid + c, 1 << f), (r2 * grid + c2, 1 << back)):
            mask[i] = mask[i] & ~bit if open_it else mask[i] | bit

    for step in closed:
        toggle(step, True)
    # From everything open, close the deepest crossings first and keep only what some tile that matters hangs on.
    for step in closed[::-1]:
        toggle(step, False)
        if not matters <= _reachable(mask, tiles, start, grid):
            toggle(step, True)
            kept.append(step[:2] + step[3:5] + (step[6],))
    return [s for s in closed if s[:2] + s[3:5] + (s[6],) not in kept], kept


def void_tiles(surfaces, tiles, floors, mask, stand, start, matters, grid: int = 32, tile: int = 64) -> list:
    """Corner tiles (code 1) with no surface of the mesh under the stand point: one looks out of the map from there.
    Closed unless that would cut off a tile that matters. Returns the tiles closed."""
    cells = {(r, c) for r, c in _reachable(mask, tiles, start, grid) - matters if tiles[r * grid + c] & 1}
    point = {}
    for r, c in cells:
        dx, dy = stand.get(f"{r},{c}", (0, 0))
        point[(r, c)] = ((c + 0.5) * tile + dx + 0.3, (r + 0.5) * tile + dy + 0.7)
    supported = set()
    for surf in surfaces:
        pos = surf["pos"]
        for i in range(0, len(pos) - 8, 9):
            (x1, y1, z1), (x2, y2, z2), (x3, y3, z3) = pos[i:i + 3], pos[i + 3:i + 6], pos[i + 6:i + 9]
            det = (y2 - y3) * (x1 - x3) + (x3 - x2) * (y1 - y3)
            if abs(det) < 1:
                continue
            for r in range(int(min(y1, y2, y3) // tile), int(max(y1, y2, y3) // tile) + 1):
                for c in range(int(min(x1, x2, x3) // tile), int(max(x1, x2, x3) // tile) + 1):
                    if (r, c) not in cells or (r, c) in supported:
                        continue
                    x, y = point[(r, c)]
                    u = ((y2 - y3) * (x - x3) + (x3 - x2) * (y - y3)) / det
                    v = ((y3 - y1) * (x - x3) + (x1 - x3) * (y - y3)) / det
                    if u >= 0 and v >= 0 and u + v <= 1 \
                            and abs(u * z1 + v * z2 + (1 - u - v) * z3 - floors[r * grid + c]) < MAX_STEP + 5:
                        supported.add((r, c))
    closed = []
    for cell in sorted(cells - supported):
        test = list(mask)
        close_tiles(test, [cell], grid)
        if matters <= _reachable(test, tiles, start, grid):
            close_tiles(mask, [cell], grid)
            closed.append(cell)
    return closed


def _covers_body(tri, a, b, floor) -> bool:
    """Does vertical triangle `tri` stand across segment a-b between BODY_LOW and BODY_HIGH above `floor`?"""
    # Horizontal footprint: the two vertices farthest apart in the plane.
    pts = [(t[0], t[1]) for t in tri]
    best, ends = -1.0, (pts[0], pts[1])
    for i in range(3):
        for j in range(i + 1, 3):
            d = (pts[i][0] - pts[j][0]) ** 2 + (pts[i][1] - pts[j][1]) ** 2
            if d > best:
                best, ends = d, (pts[i], pts[j])
    if best < 4.0 or not segments_cross(a, b, ends[0], ends[1]):
        return False
    # Crossing point along the move, then the triangle's height span on the vertical line there.
    (x1, y1), (x2, y2) = a, b
    (x3, y3), (x4, y4) = ends
    den = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
    if den == 0:
        return False
    t = ((x1 - x3) * (y3 - y4) - (y1 - y3) * (x3 - x4)) / den
    px, py = x1 + t * (x2 - x1), y1 + t * (y2 - y1)
    dx, dy = x4 - x3, y4 - y3
    length = math.hypot(dx, dy)
    ux, uy = dx / length, dy / length
    s_p = (px - x3) * ux + (py - y3) * uy
    zs = []
    for i in range(3):
        p, q = tri[i], tri[(i + 1) % 3]
        sp, sq = (p[0] - x3) * ux + (p[1] - y3) * uy, (q[0] - x3) * ux + (q[1] - y3) * uy
        if (sp - s_p) * (sq - s_p) <= 0 and sp != sq:
            k = (s_p - sp) / (sq - sp)
            zs.append(p[2] + k * (q[2] - p[2]))
        elif sp == sq == s_p:
            zs += [p[2], q[2]]
    if len(zs) < 2:
        return False
    return min(zs) <= floor + BODY_LOW and max(zs) >= floor + BODY_HIGH


def _only_route(mask, tiles, cell, start, grid: int = 32) -> bool:
    """Would closing `cell` cut off tiles that are reachable now?"""
    test = list(mask)
    close_tiles(test, [cell], grid)
    return len(_reachable(test, tiles, start, grid)) < len(_reachable(mask, tiles, start, grid)) - 1


def close_tiles(mask, cells, grid: int = 32) -> None:
    """No move may enter (or leave) the given tiles."""
    for r, c in cells:
        mask[r * grid + c] = 15
        for f, (dr, dc) in enumerate(DIRS):
            r2, c2 = r - dr, c - dc  # the neighbour that steps in direction f into (r, c)
            if 0 <= r2 < grid and 0 <= c2 < grid:
                mask[r2 * grid + c2] |= 1 << f


def walk_event_cells(events, commands) -> frozenset:
    """Tiles whose events fire by entering or leaving them: the player must be able to stand there. Events that only
    fire on "use" (rune panels, levers, notes on a wall) are used from the next tile and do not count."""
    out = set()
    for e in events:
        for i in range(e["start"], e["start"] + e["count"]):
            if i < len(commands) and int(commands[i]["args"][4]) != 0:
                out.add((e["row"], e["col"]))
                break
    return frozenset(out)


def _cuts_off(mask, tiles, cell, start, allowed, grid: int = 32) -> bool:
    """Would closing `cell` leave unreachable any tile that matters (anything not in `allowed`)?"""
    test = list(mask)
    close_tiles(test, [cell], grid)
    lost = _reachable(mask, tiles, start, grid) - _reachable(test, tiles, start, grid) - {cell}
    return bool(lost - allowed)


def event_cells(events) -> frozenset:
    """Tiles holding script events (exits, triggers, NPCs): never closed by the diagonal rule."""
    return frozenset((e["row"], e["col"]) for e in events)


def spawn_cell(bsp: bytes):
    sp = export_level.read_spawn(bsp)
    return (sp["row"], sp["col"]) if isinstance(sp, dict) else tuple(sp[:2])


# Drawn over the stone, never in the way: puddles, blood, ivy, coal, cobwebs, banners, rings.
SOFT = {132, 161, 163, 175, 176, 177, 182, 190}


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    data_root, levels = sys.argv[1], sys.argv[2]
    for name in sorted(os.listdir(levels)):
        path = os.path.join(levels, name, "level.json")
        if not os.path.exists(path):
            continue
        with open(path, encoding="utf-8") as f:
            level = json.load(f)
        mask = level_move_blocks(data_root, name, level["commands"])
        solid = [f for f in level.get("surfaces", []) if level["materials"][f["material"]].get("shader") not in SOFT]
        with open(os.path.join(data_root, "maps", name + ".bsp"), "rb") as f:
            bsp = f.read()
        events, _ = export_level.read_scripts(bsp)
        protect = event_cells(events) | {spawn_cell(bsp)} | item_cells(level.get("things", []))
        pillars = mesh_pillars(solid, level["tiles"], protect=protect)
        if name not in DYNAMIC_FLOORS:  # (no fixed body height there)
            pillars &= standing_blocks(solid, level["tiles"], level["floor"], protect=protect)
        # A column never cuts off part of the level (in the last one they stood on the only way to half of it).
        for cell in sorted(pillars):
            if _cuts_off(mask, level["tiles"], cell, spawn_cell(bsp), pillars):
                pillars.discard(cell)
            else:
                close_tiles(mask, [cell])
        if name not in DYNAMIC_FLOORS:
            stacked = stacked_floors(solid, level["tiles"], level["floor"], mask, spawn_cell(bsp))
            if stacked:
                print(f"{name}: stacked floors {stacked}")
            # A statue's floor is the top of its pedestal: right for drawing it, but nobody walks there.
            statues = {(int(t["y"]) // 64, int(t["x"]) // 64) for t in level.get("things", [])
                       if "Statue" in str(t.get("name", ""))}
            close_tiles(mask, [cell for cell, _, _ in stacked if cell in statues])
        # Inside walls: only tiles you must stand on are kept (enter/leave events, pick-ups, the spawn); a tile may go
        # if all it cuts off is other such tiles or tiles whose events are used from outside.
        walk_protect = walk_event_cells(events, level["commands"]) | {spawn_cell(bsp)} | item_cells(level.get("things", []))
        inside = tiles_inside_walls(solid, level["tiles"], level["floor"], protect=walk_protect)
        use_only = event_cells(events) - walk_protect
        inside -= {cell for cell in inside if _cuts_off(mask, level["tiles"], cell, spawn_cell(bsp), inside | use_only)}
        close_tiles(mask, inside)
        if inside:
            print(f"{name}: tiles inside walls closed at {sorted(inside)}")
        # The lava caverns raise and lower their floors by script (EV_LERPFLAT): their steps are not fixed.
        steps = [] if name in DYNAMIC_FLOORS else step_blocks(level["tiles"], level["floor"], mask, spawn_cell(bsp), protect)
        if steps:
            print(f"{name}: {len(steps)} too-tall steps closed {steps[:12]}")
        before = list(mask)
        walls = mesh_wall_blocks(solid, level["tiles"], level["floor"], mask, protect=protect)
        level["move_block"] = mask
        level["stand"] = stand_offsets(solid, level["tiles"], level["floor"])
        if name not in DYNAMIC_FLOORS:
            before_walls = _reachable(mask, level["tiles"], spawn_cell(bsp), 32)
            # Plain floor, and whatever holds an event or a pick-up; tiles of code 1 hold walls and may go.
            matters = {(r, c) for r, c in before_walls if not level["tiles"][r * 32 + c] & 1}
            matters |= (walk_protect | event_cells(events)) & before_walls
            closed, kept = wall_crossings(solid, level["tiles"], level["floor"], mask, level["stand"],
                                          spawn_cell(bsp), matters)
            print(f"{name}: {len(closed)} steps through mesh walls closed, kept {kept}")
            void = void_tiles(solid, level["tiles"], level["floor"], mask, level["stand"],
                              spawn_cell(bsp), matters)
            if void:
                print(f"{name}: corners without floor closed {void}")
        if walls:
            changed = [(i // 32, i % 32, before[i] ^ mask[i]) for i in range(len(mask)) if before[i] != mask[i]]
            print(f"{name}: {walls} moves through mesh walls closed {changed[:40]}")
        if pillars:
            print(f"{name}: mesh columns closed at {sorted(pillars)}")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(level, f, separators=(",", ":"))
        print(f"{name}: {sum(bin(m).count('1') for m in level['move_block'])} blocked moves")


if __name__ == "__main__":
    main()
