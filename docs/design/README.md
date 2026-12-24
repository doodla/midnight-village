# Design handoff: Shadow paper

The art and the first mocks of the one look. What a screen must do and say: `docs/specs/frontend/first-time-play.md`
(`just brief <screen>` quotes it). How it moves and feels: `feel.md`. The app icon: `app-icon.md`. What the app
looks like now: `just look <state>` and `just screens`, never these mocks.

- `mocks/`: the first mocks at 390x844, PNG and markup (`*.dc.html`, every value inline; image `src` values only
  resolve in the mock canvas, so use `art/`). `10-the-count` and `11-results` show screens since replaced by the end
  board. Where a mock and the spec differ, the spec wins. The owner's verdict on them: close enough; build them and
  iterate on the real app. The canvas where he comments: https://claude.ai/artifact/AQ2LuLA5KkRPXHiZoGb6j9 ("Round 4").
- `art/`: the originals (role portraits, tokens, scenes, card backs, the end board's and the dawn's pieces, the layered
  headers). Each folder's `PROVENANCE.md` says how its pictures were made and, for the layers, how far each may move:
  read it before remaking that art.

## How art gets in

Originals live under `docs/design/art/`; the app ships phone-sized WebP made from them by `frontend/tool/skin_art.py`
(`just skin-art`; deterministic). The skin names every picture and its size (`ArtSet`); `skin_contract_test.dart` fails
a size that is wrong or a file nothing declares, `layered_scene_test.dart` holds a layered header to its `flat.jpg`.
Flutter's asset folders are not recursive: a new folder is a new line under `flutter: assets:` in `pubspec.yaml`.
Nothing ships that nothing draws: a picture or layer no skin uses is removed, with its master.

## How the art was made

Generated, then meant to be tidied by one illustrator later; the portraits' and tokens' prompts
are in `docs/design/art/roles/` and `docs/design/art/tokens/` (`PROVENANCE.md`).
All art is original to this app. Do not copy the published game's card art. Ask the owner before
generating a large batch.
