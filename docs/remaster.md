# Remaster look

Goal: a much sharper, richer image that still reads as Orcs & Elves. Every remaster asset is derived from the
original data on the user's machine; `--classic` always shows the untouched DS look.

## Textures (walls, floors, ceilings)

- Real-ESRGAN `realesrgan-x4plus`, ×4.
- Each texture is tiled 3×3 before upscaling and the center is cropped, so repeating surfaces stay seamless.
- A normal map is generated from the upscaled luminance for per-pixel lighting.

## Sprites (monsters, NPCs, items, decorations) — "variant 10"

Picked from ten candidates rendered on the Orc Recruit. Per animation frame:

1. Transparent pixels are filled with neighboring colors (no color-key halo).
2. Real-ESRGAN `realesrgan-x4plus`, ×4. The anime model was rejected: it flattened the painted look.
3. Colors are snapped back to the original sprite's palette, so the DS colors are preserved exactly.
4. Alpha is resized separately and thresholded (crisp silhouette).
5. HD-2D self-lighting from the sprite's own normal map: key light top-left, warm rim light from the right.
6. A 3 px dark outline, so sprites read clearly against the scene.

## Lighting

Per-pixel lighting over the DS vertex colors, flickering lights on torches, sconces, fire, ovens and lava, a warm
player lantern, SSAO, bloom, filmic tonemapping and depth fog.

Implementation: [`tools/remaster.py`](../tools/remaster.py), engine `LevelLoader.remaster`.
