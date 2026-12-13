"""Desempaqueta una ROM de Orcs & Elves (NDS) en una carpeta de trabajo.

Uso:
    python tools/unpack.py <rom.nds> <carpeta_salida>

Resultado:
    <salida>/arm9.bin, arm7.bin      binarios de código
    <salida>/data/...                sistema de archivos NitroFS
    Cada *.lz se descomprime a su lado sin la extensión .lz
    (p. ej. maps/map_m01.lz -> maps/map_m01).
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
        print("Aviso: el código de juego no es YOEP (Orcs & Elves EUR).")
    n = extract_nitrofs.extract(rom, dst)
    m = 0
    for d, _, files in os.walk(os.path.join(dst, "data")):
        for f in files:
            if f.endswith(".lz"):
                p = os.path.join(d, f)
                open(p[:-3], "wb").write(lz10.decompress(open(p, "rb").read()))
                m += 1
    print(f"{n} archivos extraídos, {m} descomprimidos en {dst}")


if __name__ == "__main__":
    main()
