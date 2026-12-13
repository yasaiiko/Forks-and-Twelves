# Texturas, paletas y materiales

Implementación: [`tools/textures.py`](../../tools/textures.py).

## `shaders.bin` (descomprimido)

| Sección | Formato |
|---|---|
| Cabecera | `u32 num_palettes (384), u32 num_textures (431), u32 num_models (61), u32 ? (939)` |
| Texturas | `num_textures` × 11 bytes (ver abajo) |
| Paletas | `num_palettes` × u32: offset final de cada paleta en `palettes.bin` |
| Modelos | `num_models` × u32: offset final de cada modelo en `models.bin` |
| Materiales | Bytecode de longitud variable. **Sin descifrar**: enlaza `shader_id` → textura + paleta + animación |

### Registro de textura (11 bytes)

| Byte | Descripción |
|---|---|
| 0 | Formato DS: 1 A3I5, 2 4 colores, 3 16 colores, 4 256 colores, 5 4×4 comprimido, 6 A5I3, 7 directo |
| 1 | log2(ancho reservado / 8) (campo de `TEXIMAGE_PARAM`) |
| 2 | log2(alto reservado / 8) |
| 3 | Ancho real (0 = 256) |
| 4 | Alto real (0 = 256) |
| 5–8 | u32: offset final del bloque en `texels.bin` |
| 9–10 | u16: tamaño descomprimido |

## `texels.bin`

Un bloque [LZ10](lz10.md) por textura, concatenados sin alineación. Las imágenes están guardadas de abajo arriba.

## `palettes.bin` (descomprimido)

Colores RGB555 consecutivos; los límites vienen de la tabla de paletas de `shaders.bin`.

## `models.bin` (descomprimido)

61 display lists GX (sprites y modelos), con límites dados por la tabla de modelos de `shaders.bin`.
