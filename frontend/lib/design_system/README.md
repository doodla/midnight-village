# Design system

The kit every screen is built from. What a part is and does is its own doc comment; what it looks like is
`just look <state>` and the component sheet (`frontend/test/helpers/component_sheet.dart`); each part's look per
dress is `frontend/lib/design_system/skin/dress_inventory.dart`. The rules of the game's screens: `docs/specs/frontend/first-time-play.md`.
A line here is a rule no test, type or assert holds yet: keep it true, and when a check comes to hold one, take
its line out.

## Where information a player asks for appears

- It opens as a sheet from the bottom edge (`showSkinSheet` with a `SheetScaffold`), the same place whatever was tapped, never a popover at the touch point.
- However it closes, a double tap on its button presses nothing in the foot under it: `showSkinSheet` and `showSkinDialog` tell `FootGuard`.
- Not yet moved to the sheet: the held face of "You" on the night board, and the night on the end board (the owner asked for the sheet, 23 November 2026).

## The dress: plain, or paper (one switch per screen)

- Paper today (the owner, one by one): 01, 02, 03, 04, 06, 08, 09 and the end board; every other screen is plain until the owner chooses it.
- The plain dress is each component's own code, kept exactly as it is.
- A new game-wide scope (ground, dress, card back, Werewolf portrait) is added in `GameScopes` (`frontend/lib/design_system/skin/game_scopes.dart`), nowhere else.
- The paper language (owner, 23 November 2026): the primary is one amber piece on a darker backing; a secondary is a
  bone scrap; a quiet action is plain serif words; chips and tags are cut-paper tags; picked and done are the
  `PaperMark` alone; focus is a lifted shadow; a pin only where something is pinned to a board, never on a button.
- The end board's marks are not the `PaperMark` nor a tag (tags are votes): they are stamps in HANGED's language
  (`InkStamp`, `death_mark.dart`), each in its own ink from the skin, a card's "Go again" or "Left the game"
  (`CardStamp`, under the name) and a guest's Play again once marked, read across a table.
- `PaperScrap` and `ScrapLabel` both stay: `ScrapLabel` is 02's "Edit deck" inside a row (no pin, no 48 box), and merging them changes 02's pixels.
- The end board differs from the mock on purpose (no posts, no dim notices, a level row of middle cards, the banner
  red only for a Werewolf or lone Tanner win): `docs/specs/frontend/end-board.md` holds why.

## The pieces of first-time play

- Every hold in the kit is timed from the finger (`FingerTimedLongPress`), never by a timer.
- A face of several pages shows them all at once, stacked: two dots and a second hold were found by nobody.
- A role's art is never cropped: on a held face its window takes the art's own shape (`HeldFace`); a team's cards are the end board's, the art cut round the face, as wide as the card up to 1.8 to 1.

## The painted board (`board/`, only with `--dart-define=BOLD_BOARD=true`)

- `NightScreen.bold` is the one place that reads the switch; no workflow or deploy file sets it, and no script that releases. Checks build
  with it for themselves: `just tap-hold` (a hold on the board is a part there too) and `frontend/tool/board_moment.py`.
- One board for the evening: `BoardHost`, in `HomeGate` around its change of screens. It owns the ground, the hour and every picture. How a
  screen is laid on it:
  1. The screen is one `BoardStage(game:, hour:, pictures:, onStill:, child:)`. It builds no `BoardGround` and reads no picture itself.
  2. `hour` is the hour it wants; null keeps the one there is, but for another `game`, which begins at dusk on the same board
     (`board_evening_test.dart`). While two stages change over, the arriving one decides. With no stage on it the board
     takes in the next dusk.
  3. `pictures` are the ones it needs beside `BoardPictures.stock`; they are read now and kept as long as a stage names them. No bundle: a
     stage builds its own list (`BoardPictures.back`, `art.token(...)`).
  4. A part asks for its own picture where it draws it (`BoardPiece(art, shape:)` for a paper, `BoardPicture(art)` for any other), and is
     alone built again when it comes. Until then a paper is plain and any other place empty: nothing slow, lost or hanging holds the rest
     back (`board_hangs_test.dart`). A movement begins after `onReady` and `frameShown`, or after `HealTiming.firstRetry`.
     A part's widgets are kept until what it shows changes (`Kept`; `bold_rebuilds_test.dart` counts).
  5. `child` fills the screen and has no ground of its own. Its places come from `BoardPlaces`, which every part shares.
  6. A foot of papers is `BoardWithFoot` inside `child`: it tells the layer how high the foot reaches. The ground never moves for it.
  7. The lamp is part of the hour's light (`BoardHour.pictures`), whatever the line does. A lost line shows one thing: the paper "Try again"
     left of it, `LampWords` in `child`, which says a wait or a loss aloud too. Give it what hangs there (`taken`): it covers no card and
     no name. Never a second lantern. The lamp's place is in `BoardBands`. Its words are written
     as the names are (`TryAgain`), and its finger's place is larger than its paper.
  8. `onStill` comes when the light has changed and nothing moves: a movement of the stage's own begins then.
  9. In `TableShell` its stage is `onBoard`, so the change to it is `TableChanges.ontoBoard`.
  10. A test puts a `BoardHost` over it, as `bold_harness.dart` does.
- A lost picture is asked for again until it comes (`PictureReader`, by `AskedAgain`'s own waits);
  a paper that is not here is plain. The board comes up without what is lost or hangs, and an hour waits for its own pictures.
- The ground is one painting in bands (`BoardBands`): a short phone gives up cobbles first, then roof; only the cloth between the title and its foot gives way under a notch.
- `BoardPlaces` takes the place for "You" that leaves the largest cards. All three center cards are seen whole on every phone
  (`board_places_test.dart`); "Center" stays away where it has no room.
- A sign is as wide as its name is written (`NameFit.widest`). One name over 12 letters with a space puts each such name on two lines. The
  longest word sets the size. The viewer's own is blue (`BoardPaper`).
- The open card leaves the center cards and "You" free at every size; on 320x568 and 360x640 it covers part of the first two rows' names.
  For large text its portrait gives up height before its words do.
- What stands still is not painted again (`board_paints_test.dart` counts): what fades, moves or lies in a `LayoutBuilder` has its own layer.
- The app loads its papers and draws none: `frontend/tool/board_papers.py` cuts them.
- No picture may go up to the graphics side inside a movement: `frontend/tool/board_moment.py --check` counts them, by hand, not on GitHub.
  What a movement will need is taken in while the board stands still (`TakenIn`), without a word or a role said.

## The skin: one look, values from the skin

- Copy a screen from the component sheet, which rebuilds each mock from the kit, not from a mock's pixels.
- A new font is registered with its OFL licence in `frontend/lib/main.dart`, and only the weights the type roles use ship.
- A torn piece is a `TornPaper` (`deckledPaper` makes one), never a plain `ShapeDecoration` over a `DeckleBorder`: it is drawn once
  (`paint_cache_test.dart`); a test that reads paint calls walks inside `drawnStraight`.

## Press and Ambient (`feel/`)

- A finger down as the page goes to the back or loses its focus is let go for everything it was on (`LostFingers`, once, in `App`): its lift may never come.
- A phone held sideways sees only `UprightSign` (`Upright`, once, in `App`). The app under it stays mounted, running and laid out as when last upright; fingers are let go, Back does nothing.
- A tap or hold presses its own `Pressable` (`settled_parts.dart` finds each), not a barrier, `UntilTouched` or fields; a hold showing its face gives the press back.
- A button only the server can answer: `PrimaryButton.tap`, `SentTap`; one whose next tap undoes it, in `DoublePressOnce`; one that stays pressed once answered, `PrimaryButton.stays` (08, 04).
- A locked part keeps `enabled` and still answers a press; only a part that must not move turns it off.
- `ControlTaps` hears every tap a `Pressable` takes or a screen reader makes.
- `Ambient.continuous` is only for something whose job is to show a wait (`HangingLantern`, `BusyGlow`).
- An `Ambient` loop drives paint only: hand it to a painter's `repaint:` or a `FadeTransition`, never an `AnimatedBuilder` round the child.

## Keeping a new screen fast

- Build the static child once. If an animation only changes its position, size on screen or angle,
  pass it to `MotionTransform`. Flutter uses the same transform for paint, hit testing and semantics.
  Resolve inherited values during build. The matrix function runs on ticks outside build.
- A component that receives a fresh copy of unchanged input can extend `RetainedArt`. If it owns local
  state, mix `RetainedDrawing` into that state. Compare immutable values, including anything a reader hears.
  A retained callback should read the current `widget` when called. Local state, inherited dependencies and
  hot reload invalidate the drawing. Keep mutable or secret data scoped to its owner.
- Draw a skin picture with `ArtPicture`. Plan what the next screen needs with `ArtAhead` and the same
  `ArtImage.decodedFor` used by the picture. One cache key covers a bundle, file and decode size.
  `SkinLoader` prepares every potential private face before a reveal. Keep those files static.
- Wrap a changing layer in a `RepaintBoundary` when a repaint would spread to a large still area.
  A boundary saves Flutter paint work. Skwasm can still replay its paths on every frame.
  `TornPaper` owns the optional image of a static decoration and drops it on movement or memory pressure.
  All of them share one limit (`PaperSurface.limit`): 48 MiB, or 12 MiB on a phone with under 4 GB
  of memory or in a browser that does not say how much there is.
  First come, first served: a paper there is no room for is drawn as shapes, in every picture.
  Text, game information and controls stay outside that image.
- A small still sign that several places show at once (the hourglass on each waiting player's tag) is a `SharedSign` with a
  `SignPainter`: it is shown from a finished picture, held once per look, size and pixel ratio, in the same memory as the
  papers, and turned signs show it too. Its edges may be one dot softer than its shapes', so at a pixel ratio under 2 the
  shapes are drawn. `still_signs_test.dart` fails a small sign that is drawn from its shapes in every picture while the
  card turns.
- Add a catalogue example. Use `recordWork` from `frontend/test/helpers/still_screen.dart` around the update
  or animation in a widget test. Check the changed state, a tap during movement and an unchanged update.
  Compare a real release in Chrome using the [phone bench](../../../docs/dev/chrome-performance.md).

## Changes of screen (`PhaseChange`)

- A change of screen is declared once, a `PhaseChange` (`frontend/lib/design_system/feel/phase_change.dart`); the shell plays it
  (`SceneSwitcher`, `CardFlight`); a screen never times its own arrival. The game's: `TableChanges`; any other is the crossfade.
- Nothing in a change waits: the arriving screen takes every touch from its first frame (its foot: `FootGuard`); a touch
  settles the change and is that control's press. Reduce motion: a cut (`act_time_test.dart`, `dawn_taps_test.dart`, `nightfall_taps_test.dart`).
- A change moves only what is painted: a slide, a fold, one fade of a layer. No blur, filter, saveLayer, new
  full-screen layer, or clip, mask or path per frame; a fold never takes a picture of the screen.
- A carried card is face down in every frame; what a change brings is decoded while the screen before it is up (`ArtAhead`).
- A screen marks its parts (`ChangePart`); the rest is the ground, faded in its own paint (`ScreenPart.ground`).
- The dawn's sky takes the dawn's time and the paper stays quick: the sky's stretches are fractions of `Motion.dawn`.
- The nightfall is the same stage the other way (`SkyTurn.nightfall`), no sun: the table's evening drains behind the
  roofs (`lightEbbs`), the moon rises alone and rests behind 04's card; on 06, or on 04's wait, it becomes that
  screen's own moon (`MoonHome`); the wait's village moon follows it there, under its clouds (`SceneLead`).
- At both, and as play again brings all home (`SkyTurn.evening`), the friends' houses stand on the hill behind the roofs
  (`VillageScope`), one window each, turning in seat order (`windowsDark`, `windowsLight`, `windowsHome`): an ember for a
  phone that is away. Never by role or act.
  On 04's wait, which brings its own village, they go out as it rises (`housesGo`).
- The vote opening is the same stage by day (`SkyTurn.afternoon`): the sun steps a short way on (`sunSteps`), never sets.
- The vote ending is the dusk (`SkyTurn.dusk`): the sun sets behind the roofs, the sky reddens, the birds come, and
  the village goes as one to the band the end board tells it (`SkyHome`). Once it is home the board's own sky takes
  over, drawn the same, and the gallows, which only that band has, fade in where they stand (`LayeredArt.fades`).
- A held frame's data landing once the frame stands lands on it (`SceneSwitcher.landed`): on 04's wait the village and
  title stay, its lantern folds away and the card stands from that frame (`TableChanges.cardLands`, `card_lands_test.dart`);
  on 09's and 10's the board does (`TableChanges.boardLands`).
- A full-screen tap that only finishes a motion (the end board) is no button to a screen reader (`excludeFromSemantics`); every button primitive carries its own tap in its semantics.

## Sound and the field recorder

- Only the shell drives the theme (`Sounds.claimTheme()`), and nothing sets it from a `dispose`: the switcher keeps two screens alive at once.
- The field recorder names a tap by its screen and the kind of control (`control_kind.dart`), never its words, so a summary holds no name, role, card or vote.
