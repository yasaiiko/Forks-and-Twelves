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


DIAGONAL_REACH = 30  # a 45-degree corner chamfer sits 22.6 units from the tile centre (where the camera stands); 28.3 for deeper cuts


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


def close_tiles(mask, cells, grid: int = 32) -> None:
    """No move may enter (or leave) the given tiles."""
    for r, c in cells:
        mask[r * grid + c] = 15
        for f, (dr, dc) in enumerate(DIRS):
            r2, c2 = r - dr, c - dc  # the neighbour that steps in direction f into (r, c)
            if 0 <= r2 < grid and 0 <= c2 < grid:
                mask[r2 * grid + c2] |= 1 << f


def event_cells(events) -> frozenset:
    """Tiles holding script events (exits, triggers, NPCs): never closed by the diagonal rule."""
    return frozenset((e["row"], e["col"]) for e in events)


def spawn_cell(bsp: bytes):
    sp = export_level.read_spawn(bsp)
    return (sp["row"], sp["col"]) if isinstance(sp, dict) else tuple(sp[:2])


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
        with open(os.path.join(data_root, "maps", name + ".bsp"), "rb") as f:
            bsp = f.read()
        events, _ = export_level.read_scripts(bsp)
        protect = event_cells(events) | {spawn_cell(bsp)}
        pillars = mesh_pillars(level.get("surfaces", []), level["tiles"], protect=protect)
        close_tiles(mask, pillars)
        level["move_block"] = mask
        if pillars:
            print(f"{name}: mesh columns closed at {sorted(pillars)}")
        with open(path, "w", encoding="utf-8") as f:
            json.dump(level, f, separators=(",", ":"))
        print(f"{name}: {sum(bin(m).count('1') for m in level['move_block'])} blocked moves")


if __name__ == "__main__":
    main()
