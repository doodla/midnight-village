# The friends' houses: where they came from

`FriendHouse` (`frontend/lib/design_system/village/friend_house.dart`) draws one house per friend from three fronts,
five lit glasses and the friend's sign. Original to this app. `just village-art` cuts the masters here out of `docs/design/art/village/raw/houses.webp`,
then `just skin-art` writes `frontend/assets/skins/shadow_paper/village/`. Both are deterministic.

| File | What it is |
|---|---|
| `docs/design/art/village/raw/houses.webp` | what the image model gave, lossless: three fronts on green (`gpt-image-2`, 1536 x 1024, quality high, 24 December 2026; one of 5 calls) |
| `house_low.png`, `house_tall.png`, `house_broad.png` | one wall width (300, with 40 of eave on each side), flat foot, window dark |
| `light_1.png` to `light_5.png` | the lit glass alone, laid over any of the three; no image model |
| `ember.png` | a dropped phone's light: one low piece behind the sign; no image model |
| `hill.png` | the hill of the far street (`SkyStage`): the houses' own paper, its top torn by the script; no image model |
| `roofs.png` | the roofs before that hill: the dawn gallows' two roof layers, the ragged ridge cut clean and two lit windows dark; no image model |
| `sign_<token>.webp` (app only) | the emblem of `docs/design/art/tokens/<token>.jpg` cut out in one dark paper by `just skin-art`; no image model |

References sent with the call: pieces of `docs/design/art/layers/night-village/flat.jpg` and `docs/design/art/layers/dawn-gallows/flat.jpg`, so the houses are
cousins of the village behind them.

What `frontend/tool/village_art.py` changes, and why:

- off the green, blues graded to our indigo, darks lifted;
- the raw window (its bars made a cross, its glass was too small for a sign) is papered over with the wall's own paper and a
  larger one is cut: a frame, dark glass set back in it, one thin bar high up;
- roofs pressed flatter and walls cut lower, so two rows of five stand on a 360 x 640 phone;
- walls darker than roofs and dark at their right side, so houses wall to wall stay apart;
- the light is its own picture: three flat papers, brown at the edge, brightest behind the sign, a third less bright than the
  amber button; five of them, so a street is not one window ten times.

What was thrown away: three pictures with pointed church windows and white sills (they read as chapels beside our roofs, and
as pasted on), and a second set of plain fronts with weaker roofs.

## Prompt of the kept picture

> Three separate small village house fronts at night, close cousins of the crooked houses in the two reference
> pictures: the same thick matte paper, the same dusty midnight indigo, the same slightly crooked hand-cut shapes, the
> same light from the upper left. Seen perfectly straight on, flat, no perspective, side by side with wide empty gaps
> between them.
>
> Handmade cut-paper collage made with scissors and a craft knife: few, big, simple pieces of coarse paper, each a
> flat matte colour with visible grain and a thin paler cut edge, laid on one another with a hard cast shadow falling
> down and to the right. No photographic texture, no planks, no bricks, no painted detail, no gloss, no 3D render, not
> vector.
>
> Each house is squat and compact: the whole house, roof included, is about as tall as it is wide. Plain wall with
> straight vertical sides and a perfectly flat level foot, all three feet on the same line, all three walls the same
> width. The roofs are uneven, steep, a little crooked, made of one or two folded paper sheets in a slightly lighter
> dusty indigo so the outline reads against a night sky; they reach only a little past the walls. First house: a low
> crooked gable leaning a little to the left. Second house: the tallest, a steep uneven gable with one small crooked
> chimney. Third house: a broad front roof that sags, with one patched corner, its lower edge well above the window.
>
> Each house has exactly one window: a big plain cottage window, almost square, a little taller than wide, straight
> sides and a flat top, filling nearly half the width of the wall, sitting low in the middle of the wall, the same
> size and at the same height in all three. A simple narrow frame of dark brown-indigo paper and one thin upright bar
> and one thin level bar set high, so the glass has two small upper panes and two tall lower panes. The glass is one
> flat lantern-amber paper, evenly lit. No white sill, no light on the wall, no glow round the window, no door, no
> other window, no people.
>
> The houses stand isolated on a perfectly flat, uniform, pure chroma-key green background (#00FF00), no ground, no
> shadow on the green, no text, no letters, no symbols, no watermark.
