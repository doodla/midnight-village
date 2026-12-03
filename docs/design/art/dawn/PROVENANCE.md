# The dawn's stage: where the pieces came from

The dawn (night board 06 to talk 08) folds the night's parts away over a stage of its own: the night
sky giving way to the day's, the moon setting, the sun climbing, the village's roofs in front
(`frontend/lib/design_system/primitives/dawn_sky.dart`). Two pieces of it are here; the rest are the
layered scenes' own (`docs/design/art/layers/`: the dawn's `sky_plate`, `roofs_mid` and
`roofs_near`, the night's `moon`).

Both were made by hand in code, with no image model, by makeart.py (in board/design-partner/source on
the design-partner-pictures branch) (numpy, OpenCV and Pillow, seeded: `default_rng(11)`), and copied
here unchanged. `just skin-art` writes them to `frontend/assets/skins/shadow_paper/dawn/` as WebP at
their own size.

| Piece | Size | Made by | Texture came from |
|---|---|---|---|
| `sun_warm.png` | 420 x 420 RGBA | sixteen rays (long amber, short pale) and two discs, each a polygon cut with a slightly shaky scissor edge, filled with paper grain | the grain of 04's `moon` layer |
| `sky_night.png` | 1024 x 768 RGB | three bands of night blue with torn edges (a random walk), each edge lit on its top and shaded above | the grain of the dawn's `sky_plate` |
