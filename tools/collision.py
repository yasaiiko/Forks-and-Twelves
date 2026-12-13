"""Line collision for tile moves (docs/formats/maps.md, "Collision").

The original does not stop at the tile grid: BSP lines inside walkable tiles (octagonal pillars, chamfered
corners, diagonal walls, counters around NPCs and riddle doors) also block. A move between two tiles is blocked
when a line crosses the segment joining the tile centres. Lines with bit 3 of flag byte 2 do not block: they are
the frames of exits and doorways. Doors are left to the door logic.

Output per tile: 4-bit mask of blocked directions, bit i = engine direction i (0 N, 1 E, 2 S, 3 W).

Usage: python tools/collision.py <gamedata/data> <gamedata/levels>   (updates every level.json in place)
"""
import json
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


def move_blocks(lines, tiles, door_ids, grid: int = 32, tile: int = 64) -> list:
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
    return mask


def level_move_blocks(data_root: str, name: str, commands) -> list:
    with open(os.path.join(data_root, "maps", name + ".bsp"), "rb") as f:
        bsp = f.read()
    lines = export_level.read_lines(bsp)
    return move_blocks(lines, export_level.read_tiles(bsp), set(export_level.door_lines(lines, commands)))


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
        level["move_block"] = level_move_blocks(data_root, name, level["commands"])
        with open(path, "w", encoding="utf-8") as f:
            json.dump(level, f, separators=(",", ":"))
        print(f"{name}: {sum(bin(m).count('1') for m in level['move_block'])} blocked moves")


if __name__ == "__main__":
    main()
