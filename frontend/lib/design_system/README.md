# Design system

The kit every screen is built from. What a part is and does is its own doc comment; what it looks like is
`just look <state>` and the component sheet (`frontend/test/helpers/component_sheet.dart`); each part's look per
dress is `frontend/lib/design_system/skin/dress_inventory.dart`. The rules of the game's screens: `docs/specs/frontend/first-time-play.md`.
A line here is a rule no test, type or assert holds yet: keep it true, and when a check comes to hold one, take
its line out.

## Where information a player asks for appears

- It opens as a sheet from the bottom edge (`showSkinSheet` with a `SheetScaffold`), the same place whatever was tapped, never a popover at the touch point.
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
     (`board_evening_test.dart`). While two stages change over, the arriving one decides.
  3. `pictures` are the ones it needs beside `BoardPictures.stock`; they are read now and kept as long as a stage names them. No bundle: a
     stage builds its own list (`BoardPictures.back`, `art.token(...)`).
  4. A part that draws one asks for that one, where it draws it: `BoardPiece(art, shape:)` for a paper, `BoardPicture(art)` for any other
     (both by `BoardHost.picture`), and only that part is built again when it comes. One not here is drawn without: a paper is plain, any
     other leaves its place empty. The `child` is seen from its first frame, whatever is on its way, and one slow, lost or hanging picture
     never holds the others back (`board_hangs_test.dart`, `board_lost_test.dart`). `onReady` says the ground is there and nothing of
     `pictures` is on its way for the first time: a movement begins once they have been on the page after that (`frameShown`), or after
     `HealTiming.firstRetry` without the slow ones.
     A stage is handed all the server tells: it keeps the widgets of a part and makes them anew only when what that part shows is another
     (`Kept`), and what a finger opens is a value only its own part listens to. `bold_rebuilds_test.dart` counts.
  5. `child` fills the screen and has no ground of its own. Its places come from `BoardPlaces`, which every
     part shares: `title` (`BoardTitlePlace`), the friends' cards and names, the center cards and their paper (`BoardTrio`), `hand` for
     the open card, and `bands`.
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
- The ground is one painting laid in bands (`BoardBands`): a short phone gives up cobbles first, then roof, for the cards; nothing in
  it is squeezed.
- `BoardPlaces` tries three places for "You" (beside the last friends, tucked up between them, on a row alone) and takes the one with
  the largest cards. A center card is as large as a friend's, "You" hangs under the middle one, and "Center" hangs under the row or, where
  it has no room, stays away. All three center cards are seen whole on every phone (`board_places_test.dart`).
- A sign is as wide as its name is written, never more than the board planned (`NameFit.widest`). One name over 12 letters with a space
  puts each such name on two lines, and the sign grows up over its card. The longest word sets the size: 14 at least, and only where no
  card would have a place, or for one long word, down to 12. The viewer's own is blue, its round sign dark on bone (`BoardPaper`).
- The open card stands high, over roofs and lamp, and leaves the center cards and "You" free at every size, the first names as well where
  it can be read above them. On a low phone (320x568, 360x640) it cannot, and covers part of the first two rows' names. Its words follow the
  reader's text size as far as its paper holds them whole; the portrait gives up height for them first.
- An hour comes in two movements: the moon goes to its place, then the light changes and the lamp swings with it.
- What stands still is not painted again (`board_paints_test.dart` counts): each picture that fades or moves has a layer of its own, and so
  has what lies in a `LayoutBuilder`, which paints anew whenever anything in it is built.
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
- A button only the server can answer: `PrimaryButton.tap`, `SentTap`; one whose next tap undoes it, in `DoublePressOnce`.
- A locked part keeps `enabled` and still answers a press; only a part that must not move turns it off.
- `ControlTaps` hears every tap a `Pressable` takes or a screen reader makes.
- `Ambient.continuous` is only for something whose job is to show a wait (`HangingLantern`, `BusyGlow`).
- An `Ambient` loop drives paint only: hand it to a painter's `repaint:` or a `FadeTransition`, never an `AnimatedBuilder` round the child.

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
  dropped phone (at play again lit), dark for one who left. Never by role or act.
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
