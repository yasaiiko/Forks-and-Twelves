"""Extrae el sistema de archivos NitroFS de una ROM de NDS.

Uso: python extract_nitrofs.py <rom.nds> <carpeta_salida>
Solo stdlib. Escribe además arm9.bin y arm7.bin.
"""
import os
import struct
import sys


def u32(b, o):
    return struct.unpack_from("<I", b, o)[0]


def u16(b, o):
    return struct.unpack_from("<H", b, o)[0]


def walk_fnt(rom, fnt_off, dir_id, path, out):
    entry = fnt_off + (dir_id & 0xFFF) * 8
    sub_off = u32(rom, entry)
    file_id = u16(rom, entry + 4)
    p = fnt_off + sub_off
    while True:
        t = rom[p]
        p += 1
        if t == 0:
            break
        n = t & 0x7F
        name = rom[p:p + n].decode("latin-1")
        p += n
        if t & 0x80:
            sub = u16(rom, p)
            p += 2
            walk_fnt(rom, fnt_off, sub, path + name + "/", out)
        else:
            out.append((file_id, path + name))
            file_id += 1


def extract(rom: bytes, dst: str) -> int:
    """Vuelca arm9/arm7 y NitroFS en dst. Devuelve el número de archivos."""
    fnt_off, fat_off = u32(rom, 0x40), u32(rom, 0x48)
    files = []
    walk_fnt(rom, fnt_off, 0xF000, "", files)
    os.makedirs(dst, exist_ok=True)
    for name, ho, lo in (("arm9.bin", 0x20, 0x2C), ("arm7.bin", 0x30, 0x3C)):
        start, size = u32(rom, ho), u32(rom, lo)
        open(os.path.join(dst, name), "wb").write(rom[start:start + size])
    for fid, rel in files:
        a, b = u32(rom, fat_off + fid * 8), u32(rom, fat_off + fid * 8 + 4)
        out = os.path.join(dst, "data", rel)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        open(out, "wb").write(rom[a:b])
    return len(files)


def main():
    rom_path, dst = sys.argv[1], sys.argv[2]
    n = extract(open(rom_path, "rb").read(), dst)
    print(f"{n} archivos extraídos")


if __name__ == "__main__":
    main()
