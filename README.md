# Forks and Twelves

Recreación libre del motor de **Orcs & Elves** (Nintendo DS, 2007) para PC y otras plataformas modernas, al estilo
de OpenMW o los source ports de Doom: un motor nuevo que lee los datos de **tu propia copia** del juego y lo
ejecuta con mejoras (alta resolución, pantalla ancha, ratón y mando, una sola pantalla).

> **Este repositorio no contiene ningún dato del juego original** (ni ROM, ni texturas, ni mapas, ni sonidos, ni
> textos). Necesitas un volcado legal de tu propio cartucho. Proyecto no oficial, sin relación con id Software,
> Fountainhead Entertainment ni Electronic Arts. *Orcs & Elves* es marca de sus respectivos propietarios.

## Estado

| Fase | Objetivo | Estado |
|---|---|---|
| 0 | Extracción de la ROM y descompresión | ✅ Hecho |
| 1 | Formatos de mapa (`.bsp`, mapa, luz) y visor 3D | 🚧 En curso |
| 2 | Entidades, sprites y texturas | ⏳ |
| 3 | Jugabilidad: movimiento por casillas, combate por turnos, inventario | ⏳ |
| 4 | Scripts, diálogos, misiones y cinemáticas | ⏳ |
| 5 | Remaster: widescreen, alta tasa de refresco, UI de una pantalla | ⏳ |

## Estructura

```
tools/        Utilidades en Python (solo stdlib) para extraer y convertir los datos de la ROM
docs/formats/ Especificación de los formatos de archivo, según se van descifrando
engine/       Motor del juego (Godot 4), a partir de la fase 1
```

## Uso rápido

Requisitos: Python 3.10+.

```sh
# Desempaqueta tu ROM en gamedata/ (carpeta ignorada por git)
python tools/unpack.py ruta/a/tu/orcs_elves.nds gamedata

# Exporta la geometría de un nivel a OBJ (Blender, Godot…)
python tools/mapgeo.py gamedata/data/maps/map_m01 work/map_m01.obj

# Vuelca las texturas a PNG (requiere Pillow)
python tools/textures.py gamedata/data work/tex
```

Versión probada: `ORCS & ELVES`, código de juego `YOEP` (Europa, multi-idioma).

## Documentación

- [Contenido de la ROM](docs/formats/rom.md)
- [Compresión LZ10](docs/formats/lz10.md)
- [Mapas](docs/formats/maps.md)
- [Texturas, paletas y materiales](docs/formats/textures.md)

## Licencia

Código bajo [GPL-3.0](LICENSE). Los datos del juego original siguen siendo propiedad de sus autores.
