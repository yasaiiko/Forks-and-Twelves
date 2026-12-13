"""Tests for tools/. Run: python -m unittest discover tests

Unit tests use synthetic data and always run. Golden tests need an unpacked ROM in gamedata/
(python tools/unpack.py <rom> gamedata) and are skipped otherwise.
"""
import os
import struct
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
DATA = os.path.join(ROOT, "gamedata", "data")
HAVE_DATA = os.path.isfile(os.path.join(DATA, "shaders.bin"))

import gx  # noqa: E402
import lz10  # noqa: E402

def read(*parts):
    with open(os.path.join(DATA, *parts), "rb") as f:
        return f.read()


GOLDEN_POLYS = {
    "map_bug": 4797, "map_forge": 8420, "map_hub": 4113, "map_lava": 10643, "map_m01": 8127,
    "map_m02": 9783, "map_m03": 11132, "map_m04": 13824, "map_m05": 13081, "map_m06": 10896,
    "map_m07": 10127, "map_m08": 8351, "map_menu": 4725, "map_test": 162,
}


class TestLZ10(unittest.TestCase):
    def test_literals_and_backref(self):
        # "abc" as literals, then a back-reference of length 6 at distance 3 -> "abcabcabc"
        data = bytes([0x10, 9, 0, 0, 0b00010000, ord("a"), ord("b"), ord("c"), 0x30, 0x02])
        self.assertEqual(lz10.decompress(data), b"abcabcabc")

    def test_rejects_other_types(self):
        with self.assertRaises(ValueError):
            lz10.decompress(b"\x11\x00\x00\x00")


class TestGX(unittest.TestCase):
    def test_quad_with_scale_and_translation(self):
        def vtx10(x, y, z):  # 4.6 fixed point
            return (int(x * 64) & 0x3FF) | ((int(y * 64) & 0x3FF) << 10) | ((int(z * 64) & 0x3FF) << 20)

        # command word bytes (low first): SCALE, TRANS, NOP, NOP; then SCALE x2 and TRANS (1, 0, 0)
        data = struct.pack("<I", 0x00001C1B) + struct.pack("<6I", 2 << 12, 2 << 12, 2 << 12, 1 << 12, 0, 0)
        # BEGIN quads, 3 vertices, then 1 vertex + END
        data += struct.pack("<I", 0x24242440) + struct.pack("<4I", 1, vtx10(0, 0, 0), vtx10(1, 0, 0), vtx10(1, 1, 0))
        data += struct.pack("<I", 0x00004124) + struct.pack("<I", vtx10(0, 1, 0))
        g = gx.GX()
        self.assertEqual(g.run(data), len(data))
        self.assertEqual(len(g.polys), 1)
        xs = sorted({v[0] for v in g.polys[0].verts})
        self.assertEqual(xs, [2.0, 4.0])  # (x + 1) * 2


class TestRemaster(unittest.TestCase):
    def test_flat_texture_gives_flat_normals(self):
        from PIL import Image
        import remaster
        n = remaster.normal_map(Image.new("RGB", (16, 16), (120, 120, 120)))
        self.assertEqual(n.getpixel((5, 5)), (127, 127, 255))

    def test_ramp_tilts_normals_and_tiles_seamlessly(self):
        from PIL import Image
        import remaster
        img = Image.new("RGB", (16, 16))
        for x in range(16):
            for y in range(16):
                img.putpixel((x, y), (x * 16,) * 3)
        n = remaster.normal_map(img)
        self.assertLess(n.getpixel((8, 8))[0], 127)  # brighter to the right -> normal leans left

    def test_fill_transparent_removes_key_color(self):
        from PIL import Image
        import remaster
        img = Image.new("RGBA", (8, 8), (255, 0, 255, 0))
        img.putpixel((4, 4), (10, 200, 30, 255))
        filled = remaster._fill_transparent(img)
        self.assertEqual(filled.getpixel((0, 0)), (10, 200, 30))

    def test_sprite_style_keeps_palette_and_shape(self):
        from PIL import Image
        import remaster
        src = Image.new("RGBA", (8, 8), (0, 0, 0, 0))
        for x in range(2, 6):
            for y in range(2, 6):
                src.putpixel((x, y), (200, 40, 40, 255))
        up = remaster._fill_transparent(src).resize((32, 32))
        out = remaster.style_sprite_frame(up, src)
        self.assertEqual(out.size, (32, 32))
        self.assertEqual(out.getpixel((0, 0))[3], 0)  # far corner stays transparent
        self.assertEqual(out.getpixel((16, 16))[3], 255)  # body stays opaque
        self.assertEqual(out.getpixel((6, 16))[3], 255)  # outline ring around the body


@unittest.skipUnless(HAVE_DATA, "needs gamedata/ (python tools/unpack.py <rom> gamedata)")
class TestGolden(unittest.TestCase):
    def test_file_counts(self):
        n = sum(len(f) for _, _, f in os.walk(DATA))
        lz = sum(1 for _, _, fs in os.walk(DATA) for f in fs if f.endswith(".lz"))
        self.assertEqual(lz, 133)
        self.assertEqual(n, 170 + 133)  # originals + decompressed copies

    def test_all_maps_parse_with_golden_polygon_counts(self):
        import mapgeo
        for name, expected in GOLDEN_POLYS.items():
            with self.subTest(map=name):
                chunks = mapgeo.read_chunks(read("maps", name))
                polys = [p for _, ps in chunks for p in ps]
                self.assertEqual(len(polys), expected)
                self.assertTrue(all(p.shader is not None for p in polys))

    def test_texture_and_shader_tables(self):
        import textures
        raw = read("shaders.bin")
        texs, pals, mods, _ = textures.load_index(raw)
        self.assertEqual((len(texs), len(pals), len(mods)), (431, 384, 61))
        shaders = textures.load_shaders(raw)  # raises if misaligned
        self.assertEqual(sum(len(v) for v in shaders.values()), 939)
        texels = read("textures", "texels.bin")
        self.assertEqual(texs[-1].end, len(texels))
        for t in texs[:40]:
            self.assertEqual(len(lz10.decompress(texels[t.start:t.end])), t.size)

    def test_tile_grid_matches_geometry(self):
        import export_level
        import mapgeo
        for name in ("map_test", "map_m01", "map_m04"):
            with self.subTest(map=name):
                bsp = read("maps", name + ".bsp")
                tiles = export_level.read_tiles(bsp)
                chunks = mapgeo.read_chunks(read("maps", name))
                floor_tiles = set()
                for _, ps in chunks:
                    for p in ps:
                        zs = [v[2] for v in p.verts]
                        if max(zs) - min(zs) < 0.5 and max(zs) <= 8:  # flat and low: floor
                            cx = sum(v[0] for v in p.verts) / len(p.verts)
                            cy = sum(v[1] for v in p.verts) / len(p.verts)
                            floor_tiles.add((int(cy // 64), int(cx // 64)))
                walls = [t for t in floor_tiles if 0 <= t[0] < 32 and 0 <= t[1] < 32 and tiles[t[0] * 32 + t[1]] == 5]
                self.assertLess(len(walls), len(floor_tiles) * 0.05, f"floor over wall tiles: {walls[:5]}")

    def test_spawn_is_floor_in_every_playable_level(self):
        import export_level
        for name in GOLDEN_POLYS:
            if name == "map_menu":
                continue
            with self.subTest(map=name):
                bsp = read("maps", name + ".bsp")
                sp = export_level.read_spawn(bsp)
                self.assertEqual(export_level.read_tiles(bsp)[sp["row"] * 32 + sp["col"]], 0)

    def test_entity_defs(self):
        import export_level
        ents = export_level.read_entities(DATA)
        self.assertEqual(ents[17]["name"], "Orc Recruit")
        self.assertEqual(ents[17]["kind"], "monster")
        self.assertEqual(ents[69]["name"], "King Brahm")
        monsters = [e for e in ents.values() if e["kind"] == "monster"]
        self.assertEqual(len(monsters), 47)  # 46 monster defs + Egg Sack

    def test_sprite_flag_marks_monster_textures(self):
        import textures
        bank = textures.TextureBank(DATA)
        orc = bank.texs[bank.shaders[17][0].texture]
        self.assertTrue(orc.sprite)
        self.assertEqual((orc.fmt, orc.w, orc.h), (textures.FMT_256COL, 96, 96))

    def test_event_blocks_cover_every_command_once(self):
        import export_level
        for name in GOLDEN_POLYS:
            with self.subTest(map=name):
                events, commands = export_level.read_scripts(read("maps", name + ".bsp"))
                cover = [0] * len(commands)
                for e in events:
                    for i in range(e["start"], e["start"] + e["count"]):
                        cover[i] += 1
                self.assertTrue(all(c == 1 for c in cover))

    def test_level_exits_link_both_ways(self):
        import export_level
        events, commands = export_level.read_scripts(read("maps", "map_m01.bsp"))
        exits = [c for e in events for c in commands[e["start"]:e["start"] + e["count"]] if c["name"] == "EV_CHANGEMAP"]
        self.assertEqual(len(exits), 1)
        self.assertEqual(exits[0]["args"][0], 1)  # level 1 leads to level index 1 (map_m02)

    def test_potion_is_liquid_plus_translucent_glass(self):
        import export_level
        import textures
        bank = textures.TextureBank(DATA)
        parts = export_level.prop_parts(bank, 98)  # Health potion
        self.assertEqual([(m, s) for m, s, _ in parts], [(44, 98), (43, 0)])
        self.assertLess(parts[1][2], 1.0)  # glass alpha

    def test_enter_masks_match_walkable_approaches(self):
        """Byte 5 high nibble of a command = directions that trigger it when entering: 1 S, 2 W, 4 N, 8 E."""
        import export_level
        step = {1: (1, 0), 2: (0, -1), 4: (-1, 0), 8: (0, 1)}  # bit -> (d_row, d_col) of the move
        for name in GOLDEN_POLYS:
            bsp = read("maps", name + ".bsp")
            tiles = export_level.read_tiles(bsp)
            walk = lambda r, c: 0 <= r < 32 and 0 <= c < 32 and tiles[r * 32 + c] & 4 == 0
            events, commands = export_level.read_scripts(bsp)
            for e in events:
                if not walk(e["row"], e["col"]):
                    continue
                for c in commands[e["start"]:e["start"] + e["count"]]:
                    hi = c["args"][4] >> 4
                    if hi in step:
                        dr, dc = step[hi]
                        with self.subTest(map=name, tile=(e["row"], e["col"])):
                            self.assertTrue(walk(e["row"] - dr, e["col"] - dc))


if __name__ == "__main__":
    unittest.main()


class TestCollision(unittest.TestCase):
    def test_segments_cross(self):
        import collision
        self.assertTrue(collision.segments_cross((0, 32), (64, 32), (32, 0), (32, 64)))
        self.assertFalse(collision.segments_cross((0, 32), (64, 32), (32, 0), (32, 20)))
        # A chamfer touching the move only at its end does not block.
        self.assertFalse(collision.segments_cross((32, -32), (32, 32), (32, 0), (0, 32)))

    @unittest.skipUnless(HAVE_DATA, "needs gamedata/")
    def test_campaign_exits_stay_reachable(self):
        """Line collision must not cut any exit that the plain grid reaches."""
        import collision
        import export_level
        for name in ["map_m01", "map_m02", "map_m03", "map_m04", "map_m05", "map_forge", "map_m06", "map_m07",
                     "map_m08"]:
            bsp = read("maps", name + ".bsp")
            events, commands = export_level.read_scripts(bsp)
            tiles = export_level.read_tiles(bsp)
            lines = export_level.read_lines(bsp)
            mask = collision.move_blocks(lines, tiles, set(export_level.door_lines(lines, commands)))
            spawn = export_level.read_spawn(bsp)
            start = (spawn["row"], spawn["col"]) if isinstance(spawn, dict) else tuple(spawn[:2])

            def reach(use_lines):
                seen, todo = {start}, [start]
                while todo:
                    r, c = todo.pop()
                    for f, (dr, dc) in enumerate(collision.DIRS):
                        n = (r + dr, c + dc)
                        if 0 <= n[0] < 32 and 0 <= n[1] < 32 and n not in seen and not tiles[n[0] * 32 + n[1]] & 4 \
                                and not (use_lines and mask[r * 32 + c] >> f & 1):
                            seen.add(n)
                            todo.append(n)
                return seen

            plain, lined = reach(False), reach(True)
            exits = [(e["row"], e["col"]) for e in events
                     if any(c["name"] == "EV_CHANGEMAP" for c in commands[e["start"]:e["start"] + e["count"]])]
            for x in exits:
                if x in plain:
                    self.assertIn(x, lined, f"{name}: exit {x} cut off by line collision")
