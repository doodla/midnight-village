# Design system

The kit every screen is built from. What a part is and does is its own doc comment; what it looks like is
`just look <state>` and the component sheet (`frontend/test/helpers/component_sheet.dart`); each part's look per
dress is `frontend/lib/design_system/skin/dress_inventory.dart`. The rules of the game's screens: `docs/specs/frontend/first-time-play.md`.
A line here is a rule no test, type or assert holds yet: keep it true, and when a check comes to hold one, take
its line out.

## Where information a player asks for appears

- It opens as a sheet from the bottom edge (`showSkinSheet` with a `SheetScaffold`), the same place whatever was tapped, never a popover at the touch point.
- Not yet moved to the sheet: the held face of "You" on the night board, and the night on the end board (the owner asked on 23 November 2026 for it to open as this sheet).

## The dress: plain, or paper (one switch per screen)

- Paper today (the owner, one by one): 01, 02, 03, 04, 06, 08, 09 and the end board; every other screen is plain until the owner chooses it.
- The plain dress is each component's own code, kept exactly as it is: the owner has not asked for those screens.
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

## The skin: one look, values from the skin

- Copy a screen from the component sheet, which rebuilds each mock from the kit, not from a mock's pixels.
- A new font is registered with its OFL licence in `frontend/lib/main.dart`, and only the weights the type roles use ship.
- A torn piece is a `TornPaper` (`deckledPaper` makes one), never a plain `ShapeDecoration` over a `DeckleBorder`: it is drawn once and shown from that
  drawing each time something round it repaints (`paint_cache_test.dart` fails a piece drawn again); a test that reads paint calls walks inside `drawnStraight`.

## Press and Ambient (`feel/`)

- A finger down as the page goes to the back or loses its focus is let go for everything it was on (`LostFingers`, once, in `App`): its lift may never come.
- A phone held sideways sees only `UprightSign` (`Upright`, once, in `App`). The app under it stays mounted, running and laid out as when last upright; fingers are let go, Back does nothing.
- A tap or hold presses its own `Pressable` (`settled_parts.dart` finds each), not a barrier, `UntilTouched` or fields; a hold showing its face gives the press back.
- A locked part keeps `enabled` and still answers a press; only a part that must not move turns it off.
- `ControlTaps` hears every tap a `Pressable` takes or a screen reader makes.
- `Ambient.continuous` is only for something whose job is to show a wait (`HangingLantern`, `BusyGlow`).
- An `Ambient` loop drives paint only: hand it to a painter's `repaint:` or a `FadeTransition`, never an `AnimatedBuilder` round the child.

## Changes of screen (`PhaseChange`)

- A change of screen is declared once, a `PhaseChange` (`frontend/lib/design_system/feel/phase_change.dart`); the shell plays it
  (`SceneSwitcher`, `CardFlight`); a screen never times its own arrival. The game's: `TableChanges`.
- What both screens have stands (`PhaseChange.stands`): one piece, kept alive (`Stays`).
- The next screen may be made ahead (`SceneSwitcher.ahead`), in pieces (`AheadPart`), in the quiet before it: only from
  what every phone knows, out of reach (`Presence.ahead`), never waited for (`scene_ahead_test.dart`).
- Nothing in a change waits: the arriving screen takes every touch from its first frame; a touch settles the change
  and is that control's press. Reduce motion: a cut (`act_time_test.dart`, `dawn_taps_test.dart`, `nightfall_taps_test.dart`).
- A change moves only what is painted: a slide, a fold, one fade of a layer. No blur, filter, saveLayer, new
  full-screen layer, or clip, mask or path per frame; a fold never takes a picture of the screen.
- A carried card is face down in every frame; what a change brings is decoded while the screen before it is up (`ArtAhead`).
- A screen marks its parts (`ChangePart`); the rest is the ground, faded in its own paint (`ScreenPart.ground`).
- The dawn's sky takes the dawn's time and the paper stays quick: the sky's stretches are fractions of `Motion.dawn`.
- The nightfall is the same stage the other way (`SkyTurn.nightfall`), no sun: the table's evening drains behind the
  roofs (`lightEbbs`), the moon rises alone and rests behind 04's card; on 06, or on 04's wait, it becomes that
  screen's own moon (`MoonHome`); the wait's village moon follows it there, under its clouds (`SceneLead`).
- At both the friends' houses stand on the hill behind the roofs (`VillageScope`), one window each, turning in seat
  order (`windowsDark`, `windowsLight`): an ember for a dropped phone, dark for one who left. Never by role or act.
- The vote opening is the same stage by day (`SkyTurn.afternoon`): the sun steps a short way on (`sunSteps`), never sets.
- The vote ending is the dusk (`SkyTurn.dusk`): the sun sets behind the roofs, the sky reddens, the birds come, and
  the village goes as one to the band the end board tells it (`SkyHome`). Once home, the board's own sky takes
  over, and the gallows, which only that band has, fade in where they stand (`LayeredArt.fades`).
- A held frame's data landing once the frame stands lands on it (`SceneSwitcher.landed`): on 04's wait the village stays,
  its title and lantern fold away and the card stands from that frame (`TableChanges.cardLands`, `card_lands_test.dart`);
  on 09's and 10's the board does (`TableChanges.boardLands`).
- A full-screen tap that only finishes a motion (the end board) is no button to a screen reader (`excludeFromSemantics`); every button primitive carries its own tap in its semantics.

## Sound and the field recorder

- Only the shell drives the theme (`Sounds.claimTheme()`), and nothing sets it from a `dispose`: the switcher keeps two screens alive at once.
- The field recorder names a tap by its screen and the kind of control (`control_kind.dart`), never its words, so a summary holds no name, role, card or vote.

## Where the parts are (made from the files)

<!-- generated by tool/gen_docs.py (kit parts): run it with --fix, never edit by hand -->
- `primitives/`: `art_picture`, `art_precache`, `board_card_back`, `board_pieces`, `busy_glow`, `card_back_paper`, `card_link`, `chips`, `clock_banner`, `clock_candle`, `coiled_rope`, `count_badge`,
  `countdown`, `cut_paper`, `cut_title`, `death_mark`, `deck_pile`, `deckle`, `deckle_parts`, `deckled_paper`, `dots`, `drawn`, `end_lantern`, `face_down_card`, `fanned`, `finger_hold`, `fit_line`,
  `furled_scroll`, `hanging_lantern`, `hold_to_reveal`, `icon_action`, `lantern_pool`, `layered_art`, `mood`, `name_tag`, `night_rail`, `notice`, `nudge`, `one_light`, `panels`, `paper_banner`,
  `paper_card`, `paper_flip`, `paper_grain`, `paper_lantern`, `paper_light`, `paper_mark`, `paper_piece`, `paper_pin`, `paper_scrap`, `paper_seal`, `pending`, `player_row`, `player_token`,
  `primary_button`, `primary_button_kinds`, `qr_picture`, `role_card`, `role_rules`, `role_sheet_body`, `rule`, `scene_switcher`, `scrap_label`, `screen_frame`, `screen_frame_layout`,
  `screen_lantern`, `sealed_note`, `secondary_button`, `sheet_scaffold`, `skin_field`, `sky_stage`, `sky_stage_dusk`, `sliced_art`, `square_foot`, `story_card`, `swap_arrows`, `tag_chip`,
  `text_action`, `text_backing`, `tilted_paper`, `torn_paper`, `twine`, `until_touched`, `value_stepper`, `viewfinder`, `vote_slip`, `vote_tag`, `waiting_sign`, `you_seal`, `you_tag`
- `faces/`: `face_content`, `face_night_prompt`, `face_team`, `held_face`, `night_report`, `spoken_pieces`
- `night/`: `board_layout`, `choose_prompt`, `night_board`, `night_pick`, `night_story`, `night_story_view`, `own_night_card`, `pick_rule`, `story_plan`
- `teach/`: `cue_wave`, `hold_cue`, `learned_store`, `teach_once`, `teaching_hold`
- `feel/`: `ambient`, `card_flight`, `control_taps`, `glide`, `haptics`, `lost_fingers`, `made_ahead`, `part_mark`, `parted_screen`, `parted_screen_parts`, `phase_change`, `press`, `press_paint`,
  `sounds`, `stays`, `upright`, `upright_sign`
- `layout/`: `set_words`, `space`
- `skin/`: `art_set`, `card_back`, `card_back_scope`, `dress`, `dress_inventory`, `dress_style`, `elevation`, `end_art`, `game_scopes`, `ground`, `ground_scope`, `mood_palette`, `paper_parts`, `skin`,
  `skin_choice`, `skin_id`, `skin_shape`, `skin_theme`, `skin_tilt`, `skin_type`, `system_bars`, `werewolf_portrait`
<!-- end generated -->
