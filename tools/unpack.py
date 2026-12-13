"""Unpacks an Orcs & Elves (NDS) ROM into a working folder.

Usage:
    python tools/unpack.py <rom.nds> <output_dir>

Result:
    <output>/arm9.bin, arm7.bin      code binaries
    <output>/data/...                NitroFS file system
    Every *.lz is decompressed next to it without the .lz extension
    (e.g. maps/map_m01.lz -> maps/map_m01).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import extract_nitrofs  # noqa: E402
import lz10  # noqa: E402


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    rom_path, dst = sys.argv[1], sys.argv[2]
    rom = open(rom_path, "rb").read()
    if rom[0xC:0x10] != b"YOEP":
        print("Warning: game code is not YOEP (Orcs & Elves EUR).")
    n = extract_nitrofs.extract(rom, dst)
    m = 0
    for d, _, files in os.walk(os.path.join(dst, "data")):
        for f in files:
            if f.endswith(".lz"):
                p = os.path.join(d, f)
                open(p[:-3], "wb").write(lz10.decompress(open(p, "rb").read()))
                m += 1
    print(f"{n} files extracted, {m} decompressed into {dst}")


if __name__ == "__main__":
    main()
