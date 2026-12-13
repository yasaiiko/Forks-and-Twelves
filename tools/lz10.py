"""LZ10 decompressor (Nintendo DS/GBA BIOS).

Usage: python lz10.py <directory>  -> decompresses each *.lz to *.dec alongside the original.
"""
import os
import sys


def decompress(src: bytes) -> bytes:
    if src[0] != 0x10:
        raise ValueError("not LZ10 data")
    size = src[1] | (src[2] << 8) | (src[3] << 16)
    out = bytearray()
    p = 4
    while len(out) < size:
        flags = src[p]
        p += 1
        for bit in range(8):
            if len(out) >= size:
                break
            if flags & (0x80 >> bit):
                b1, b2 = src[p], src[p + 1]
                p += 2
                length = (b1 >> 4) + 3
                disp = (((b1 & 0xF) << 8) | b2) + 1
                for _ in range(length):
                    out.append(out[-disp])
            else:
                out.append(src[p])
                p += 1
    return bytes(out)


def main():
    root = sys.argv[1]
    n = 0
    for d, _, files in os.walk(root):
        for f in files:
            if f.endswith(".lz"):
                path = os.path.join(d, f)
                data = decompress(open(path, "rb").read())
                open(path[:-3] + ".dec", "wb").write(data)
                n += 1
    print(f"{n} files decompressed")


if __name__ == "__main__":
    main()
