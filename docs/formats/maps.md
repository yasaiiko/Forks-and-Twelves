# Mapas

Cada nivel `map_X` tiene tres archivos. Coordenadas del mundo: 0–2048 en X e Y (32×32 casillas de 64 unidades),
Z hacia arriba.

## `map_X` (antes `map_X.lz`): geometría de render

Secuencia de bloques, aproximadamente uno por hoja del BSP:

| Tipo | Campo | Descripción |
|---|---|---|
| u32 | `header_size` | `12 + 12 * n` |
| u32 | `list_size` | Bytes de display list |
| u32 | `n` | Número de enlaces de material |
| n × 3·u32 | `teximage_off, pltt_off, shader_id` | Offsets, dentro de la lista, de los parámetros de `TEXIMAGE_PARAM` y `PLTT_BASE` que el motor parchea al cargar, y el material (ver [texturas](textures.md)) |
| bytes | `list` | Comandos GX empaquetados de la DS |

La lista usa `MTX_SCALE` (×64) + `MTX_TRANS` (origen del bloque) y después `POLYGON_ATTR`, `BEGIN_VTXS` (quads y
triángulos), `COLOR`, `TEXCOORD`, `VTX_10`/`VTX_16`/`VTX_XY`… Posición final = `(v + trans) * scale`.
En el binario, `TEXIMAGE_PARAM` vale siempre `0x0DB30000` (marcador sin parchear).

Los 13 mapas se parsean enteros sin comandos desconocidos (162 polígonos en `map_test`, 13.824 en `map_m04`).
Implementación: [`tools/gx.py`](../../tools/gx.py) y [`tools/mapgeo.py`](../../tools/mapgeo.py).

## `map_X.bsp`: lógica, colisión y objetos

Coordenadas en bytes: unidad = 8 del mundo (1 casilla = 8). Little-endian.

| Offset | Tipo | Descripción |
|---|---|---|
| 0x00 | 7 bytes | Desconocido (`07 xx 23 d6 46 yy 00`) |
| 0x07 | u8[3] | Color RGB (suelo / niebla?) |
| 0x0A | u8[3] | Color RGB (techo?) |
| 0x0D | 12 bytes | Desconocido |
| 0x19 | u16 + n × 10 | **Nodos BSP** |
| … | u16 + n × 10 | **Líneas** (paredes) |
| … | u16 + n × 6 | **Things** (objetos colocados) |
| … | variable | Eventos / scripts (sin descifrar; 10 bytes a cero en `map_test`) |
| fin − 2560 | 512 bytes | **Mapa de casillas** 32×32, 4 bits por casilla (nibble bajo primero); `0` = transitable |
| fin − 2048 | 1024 bytes | Valor por casilla (sin identificar; constante en `map_test`) |
| fin − 1024 | 1024 bytes | Valor por casilla (sin identificar; constante en `map_test`) |

### Nodo (10 bytes)

| Byte | Descripción |
|---|---|
| 0–3 | Caja: `x1 y1 x2 y2` |
| 4 | Tipo: `0` hoja, `1` corte en X, `2` corte en Y |
| 5 | Coordenada de corte |
| 6–7 | u16: hijo A (nodo) / primera línea (hoja) |
| 8–9 | u16: hijo B (nodo) / número de líneas (hoja) |

### Línea (10 bytes)

| Byte | Descripción |
|---|---|
| 0–3 | `x1 y1 x2 y2` |
| 4–5 | Textura(s) |
| 6–9 | Flags; los bits `0x08 0x10 0x20 0x40` del byte 7 indican la orientación de la cara |

### Thing (6 bytes)

| Byte | Descripción |
|---|---|
| 0–1 | u16 desconocido (¿id/etiqueta?) |
| 2–3 | `x y` (centro de casilla: `8·n + 4`) |
| 4 | Tipo |
| 5 | Flags |
