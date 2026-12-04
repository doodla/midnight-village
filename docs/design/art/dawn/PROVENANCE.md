# The dawn's stage: where the pieces came from

The dawn (night board 06 to talk 08) folds the night's parts away over a stage of its own: the night
sky giving way to the day's (painted in code from the skin's colours), the moon setting, the sun
climbing, the village's roofs in front (`frontend/lib/design_system/primitives/dawn_sky.dart`). One
piece of it is here; the rest are the layered scenes' own (`docs/design/art/layers/`: the dawn's
`roofs_mid` and `roofs_near`, the night's `moon`).

It was made by hand in code, with no image model, by makeart.py (in board/design-partner/source on
the design-partner-pictures branch) (numpy, OpenCV and Pillow, seeded: `default_rng(11)`), and copied
here unchanged. `just skin-art` writes it to `frontend/assets/skins/shadow_paper/dawn/` as WebP at
its own size.

| Piece | Size | Made by | Texture came from |
|---|---|---|---|
| `sun_warm.png` | 420 x 420 RGBA | sixteen rays (long amber, short pale) and two discs, each a polygon cut with a slightly shaky scissor edge, filled with paper grain | the grain of 04's `moon` layer |
