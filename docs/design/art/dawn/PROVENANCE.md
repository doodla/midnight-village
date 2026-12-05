# The dawn's stage: where the pieces came from

The dawn's and the nightfall's stage (`frontend/lib/design_system/primitives/sky_stage.dart`) paints its sky in code;
its roofs and moon are the layered scenes' (`docs/design/art/layers/`). One piece is here, made
by hand in code with no image model by makeart.py (board/design-partner/source on the
design-partner-pictures branch; numpy, OpenCV, Pillow, seeded `default_rng(11)`); `just skin-art`
writes it to `frontend/assets/skins/shadow_paper/dawn/` as WebP.

| Piece | Size | Made by | Texture came from |
|---|---|---|---|
| `sun_warm.png` | 420 x 420 RGBA | sixteen rays (long amber, short pale) and two discs, each a polygon cut with a shaky scissor edge, filled with paper grain | the grain of 04's `moon` layer |
