"""Intérprete de display lists del motor 3D de la Nintendo DS (comandos GX empaquetados).

Recorre un flujo de comandos empaquetados (4 códigos de comando en una palabra, seguidos de sus parámetros) y
produce polígonos con posición, coordenadas de textura, color y la textura activa.
Solo implementa lo que usan los mapas de Orcs & Elves; avisa de cualquier otro comando.
"""
import struct

# Número de parámetros (palabras de 32 bits) por comando GX.
PARAMS = {
    0x00: 0, 0x10: 1, 0x11: 0, 0x12: 1, 0x13: 1, 0x14: 1, 0x15: 0, 0x16: 16, 0x17: 12, 0x18: 16, 0x19: 12,
    0x1A: 9, 0x1B: 3, 0x1C: 3, 0x20: 1, 0x21: 1, 0x22: 1, 0x23: 2, 0x24: 1, 0x25: 1, 0x26: 1, 0x27: 1,
    0x28: 1, 0x29: 1, 0x2A: 1, 0x2B: 1, 0x30: 1, 0x31: 1, 0x32: 1, 0x33: 1, 0x34: 32, 0x40: 1, 0x41: 0,
    0x50: 1, 0x60: 1, 0x70: 3, 0x71: 2, 0x72: 1,
}

PRIM_TRIS, PRIM_QUADS, PRIM_TRI_STRIP, PRIM_QUAD_STRIP = 0, 1, 2, 3


def _s(v, bits):
    """Entero con signo de `bits` bits."""
    return v - (1 << bits) if v & (1 << (bits - 1)) else v


class Poly:
    __slots__ = ("verts", "tex", "pltt", "attr", "shader")

    def __init__(self, verts, tex, pltt, attr):
        self.shader = None  # material, lo asigna quien conoce los enlaces (mapgeo)
        self.verts = verts  # lista de (x, y, z, s, t, (r, g, b))
        self.tex = tex      # TEXIMAGE_PARAM activo
        self.pltt = pltt    # PLTT_BASE activo
        self.attr = attr    # POLYGON_ATTR activo


class GX:
    def __init__(self):
        self.scale = [1.0, 1.0, 1.0]
        self.trans = [0.0, 0.0, 0.0]
        self.tex = 0
        self.pltt = 0
        self.attr = 0
        self.color = (1.0, 1.0, 1.0)
        self.st = (0.0, 0.0)
        self.pos = [0.0, 0.0, 0.0]
        self.prim = None
        self.strip = []
        self.polys = []
        self.unknown = {}

    # --- vértices -----------------------------------------------------------
    def _emit(self):
        x, y, z = self.pos
        # MTX_SCALE seguido de MTX_TRANS: v' = (v + t) * s
        v = ((x + self.trans[0]) * self.scale[0], (y + self.trans[1]) * self.scale[1],
             (z + self.trans[2]) * self.scale[2], self.st[0], self.st[1], self.color)
        self.strip.append(v)
        n, s = len(self.strip), self.strip
        if self.prim == PRIM_TRIS and n == 3:
            self._poly(s[:]); s.clear()
        elif self.prim == PRIM_QUADS and n == 4:
            self._poly(s[:]); s.clear()
        elif self.prim == PRIM_TRI_STRIP and n >= 3:
            a, b, c = s[-3:]
            self._poly([a, b, c] if n % 2 else [b, a, c])
        elif self.prim == PRIM_QUAD_STRIP and n >= 4 and n % 2 == 0:
            a, b, c, d = s[-4:]
            self._poly([a, b, d, c])

    def _poly(self, verts):
        self.polys.append(Poly(verts, self.tex, self.pltt, self.attr))

    # --- intérprete ---------------------------------------------------------
    def run(self, data: bytes, start: int = 0, end: int | None = None) -> int:
        """Ejecuta comandos desde `start`. Devuelve el offset donde se detuvo."""
        end = len(data) if end is None else end
        p = start
        while True:
            q = self.run_one(data, p, end)
            if q is None:
                return p
            p = q

    def run_one(self, data: bytes, p: int, end: int):
        """Ejecuta una palabra de comandos empaquetada. Devuelve el nuevo offset o None."""
        if p + 4 > end:
            return None
        cmds = data[p:p + 4]
        if any(c not in PARAMS for c in cmds):
            return None
        p += 4
        for c in cmds:
            n = PARAMS[c]
            args = struct.unpack_from(f"<{n}I", data, p) if n else ()
            p += 4 * n
            self._cmd(c, args)
        return p

    def _cmd(self, c, a):
        if c == 0x1B:
            self.scale = [_s(v, 32) / 4096 for v in a]
        elif c == 0x1C:
            self.trans = [_s(v, 32) / 4096 for v in a]
        elif c == 0x2A:
            self.tex = a[0]
        elif c == 0x2B:
            self.pltt = a[0]
        elif c == 0x29:
            self.attr = a[0]
        elif c == 0x20:
            v = a[0]
            self.color = ((v & 31) / 31, ((v >> 5) & 31) / 31, ((v >> 10) & 31) / 31)
        elif c == 0x22:
            v = a[0]
            self.st = (_s(v & 0xFFFF, 16) / 16, _s(v >> 16, 16) / 16)
        elif c == 0x40:
            self.prim = a[0] & 3
            self.strip = []
        elif c == 0x41:
            self.strip = []
        elif c == 0x23:
            self.pos = [_s(a[0] & 0xFFFF, 16) / 4096, _s(a[0] >> 16, 16) / 4096, _s(a[1] & 0xFFFF, 16) / 4096]
            self._emit()
        elif c == 0x24:
            v = a[0]
            self.pos = [_s(v & 0x3FF, 10) / 64, _s((v >> 10) & 0x3FF, 10) / 64, _s((v >> 20) & 0x3FF, 10) / 64]
            self._emit()
        elif c == 0x25:
            self.pos[0], self.pos[1] = _s(a[0] & 0xFFFF, 16) / 4096, _s(a[0] >> 16, 16) / 4096
            self._emit()
        elif c == 0x26:
            self.pos[0], self.pos[2] = _s(a[0] & 0xFFFF, 16) / 4096, _s(a[0] >> 16, 16) / 4096
            self._emit()
        elif c == 0x27:
            self.pos[1], self.pos[2] = _s(a[0] & 0xFFFF, 16) / 4096, _s(a[0] >> 16, 16) / 4096
            self._emit()
        elif c == 0x28:
            v = a[0]
            self.pos[0] += _s(v & 0x3FF, 10) / 4096
            self.pos[1] += _s((v >> 10) & 0x3FF, 10) / 4096
            self.pos[2] += _s((v >> 20) & 0x3FF, 10) / 4096
            self._emit()
        elif c == 0x00:
            pass
        else:
            self.unknown[c] = self.unknown.get(c, 0) + 1
