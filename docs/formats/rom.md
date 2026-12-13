# Contenido de la ROM

ROM de 16 MiB, título `ORCS & ELVES`, código `YOEP`, maker `69` (Electronic Arts).
Sin overlays: todo el código está en `arm9.bin` (~460 KB, sin comprimir). Contiene cadenas de depuración con nombres
de fuente (`Game.cpp`, `Entity.cpp`, `EntityDefManager.cpp`, `Applet.cpp`…): es el motor RPG para móvil de
id Software / Fountainhead, de la misma familia que *Doom RPG* y *Wolfenstein RPG*.

El sistema de archivos NitroFS tiene 170 archivos. `.lz` = comprimido con [LZ10](lz10.md).

## Raíz

| Archivo | Descripción |
|---|---|
| `entities.bin.lz` | Definiciones de entidades (monstruos, objetos…) |
| `shaders.bin.lz` | Sin identificar |
| `emitters.bin` | Emisores de partículas |
| `sintable.bin.lz` | Tabla de senos precalculada |
| `uifont.bin` | Anchos de carácter de la fuente de la UI |

## `maps/`

13 niveles: `map_m01`…`map_m08`, `map_hub`, `map_forge`, `map_lava`, `map_bug`, `map_menu` y `map_test`
(nivel de pruebas, muy pequeño). Cada uno tiene tres archivos:

| Archivo | Descripción |
|---|---|
| `map_X.bsp` | Árbol BSP / geometría |
| `map_X.lz` | Datos del mapa (geometría de render, entidades, scripts…) |
| `map_X.light` | Iluminación; siempre 3072 bytes |

## `textures/`

| Archivo | Descripción |
|---|---|
| `models.bin.lz` | Modelos / sprites |
| `palettes.bin.lz` | Paletas |
| `texels.bin` | Datos de texel |

## `images/`

`UI_Shapes.bin` + `UI_Shape_Offset.bin` y `UI_Palettes.bin` + `UI_Palette_Offset.bin`: gráficos 2D de la interfaz.

## `sounds/`

`headers.bin` (índice) y `data.bin` (~4 MB de muestras).

## `strings/<Idioma>/`

Idiomas: Dutch, English, French, German, Italian, Spanish. Por idioma: `CodeStrings`, `EntityStrings`,
`MenuStrings`, `MiscLoot`, `WandChats` y un archivo por mapa (`map_X.bin.lz`). Texto en Latin-1.
