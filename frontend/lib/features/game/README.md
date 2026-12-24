# The game: data layer and screens 04 to 10 (`frontend/lib/features/game`)

The screens' rules are in `docs/specs/frontend/first-time-play.md` and
`docs/specs/frontend/end-board.md`; the app's rules in `frontend/docs/app-rules.md`; the server's
bodies are `contract_samples/`. Each part's doc comments say how it works.
01 to 03 are `frontend/lib/features/lobby` (its README).

## Where things are

| Part | File | What it is |
|---|---|---|
| `/me/` | `frontend/lib/features/game/domain/game_me.dart` (`GameMe`) | the one strict model of a player's game; its night is the design system's parsers (`ChoosePrompt.fromMe`, `NightSeat.seatsOf`, `NightReport.fromMe`), never a second parser |
| Screen | `frontend/lib/features/game/domain/screen_table.dart` (`screenFor`, `backRuleFor`) | the one server-state to screen table, and each screen's Back rule |
| Shown screen | `frontend/lib/features/game/presentation/table_screen.dart` (`tableScreenProvider`) | applies the table; the seat kept on the device (`LastSeat`) |
| State in | `frontend/lib/features/game/presentation/live_game.dart` (`LiveGameNotifier`) | `/me/` one fetch at a time, the socket's own views and events, healing (`frontend/lib/core/healing/healing.dart`) |
| Taps out | `frontend/lib/features/game/presentation/outbox.dart` (`Outbox`) | one lane per kind (choose, vote, ready, ack), one request in flight per lane, items keyed to their stage |
| Requests | `frontend/lib/features/game/data/game_service.dart`, `frontend/lib/features/game/data/stage_requests.dart` | every stage request echoes its `stage`; a choose its prompt's `chosen` |
| Back | `frontend/lib/core/router/back_policy.dart` | one policy for the whole app: a sheet closes first, then the open `BackHandler`, then the screen's rule |
| A newer build | `frontend/lib/features/game/domain/reload_rule.dart` (`mayReloadNow`) | the one place that says when an open app may reload itself |
| The shell | `frontend/lib/features/game/presentation/shell` | `TableShell`, its changes of screen (`table_changes.dart`), the waits (`waits.dart`), 04, 06, 08 (`talk_screen.dart`), 09 (`vote_screen.dart`), who is pending on 04, 08 and 09 (`pending_names.dart`) |
| End board | `frontend/lib/features/game/presentation/end`, `domain/end_*.dart`, `frontend/lib/features/game/domain/outcome_view.dart` | the plan, what the night did to your card (`my_card.dart`, its line `own_line.dart` and `end_own_line.dart`), the reveal (`end_reveal.dart`), "What happened" (`end_story.dart`, `end_night_view.dart`) |

## Rules that bite here

- `domain` imports the night models from `frontend/lib/design_system/night` and `faces`;
  nothing in `design_system` imports a feature.
- A game screen is built only from a `/me/` of its own phase; until it lands, its own frame
  with the wait. A guest's end board holds the lobby: play again and a deal after it land with
  no read (`play_again_guest_test.dart`). A guest in What happened stays in it after play
  again (`LocalSteps.finishingStory`) until it ends, or the deal comes.
- The phone's own view on its socket is a read's equal, the first load too; an older one never
  replaces a newer (`live_game_first_view_test.dart`).
- The night falls only for a deal this phone was there for (`DealHeard`); told late, its seat names
  no stage and the screen waits for the game's own (`coming_back_to_a_game_test.dart`).
- The end board's marks (who wants another game, who has left) live on the held results
  (`EndMarks` on `GameOutcome`), outside its equality: a mark never lays the board again. A
  guest's own mark (`setAgain`) is a lobby request, not an `Outbox` lane: shown on the tap, one
  in flight, the latest tap last.
- Riverpod's own retry is off on the notifier (`noRetry`): it retries itself, and a rebuild
  would drop the taps in flight.
- Each stage asks ahead for the addresses of its taps and the next stage's (`GameService.askAhead`): a
  browser asks the server for permission before the first request to each address, a whole trip, and a game's
  addresses are new. A new tap on a new address goes there too
  (`frontend/test/features/game/presentation/ask_ahead_test.dart`).
- Only Leave exits a game: Back on 04 to 10 does nothing (`frontend/test/features/back_test.dart`
  tries every screen).
- 04, 08 and 09 show who is still pending as a seal for every player (`PendingNames`,
  `PlayerSeal`, from `progress.pending` and `progress.gone`), on the rows right over the button (`TagShelf`,
  `SquareFoot`), in seat order, the same on every phone. A player still to go is a raised paper
  disc with their sigil, a done one, you too, stamped in place to green wax, one who left the disc
  torn and grey; every seal one size, its room set by the player count and width alone
  (`PendingNames.roomFor`). A tap on a seal shows the name over it (`NameTag`, "left" after it for
  one who left) for `Motion.glance`; it sends nothing. While the seals say it no count is drawn.
  09's ballot rows are for choosing only.
  Done on the button is a bare check and a word, never the navy plate. Nothing says whom anyone
  voted for until the reveal, and the night names no one.
- `screen_table_test.dart` maps every recorded `/me/` to its screen;
  `requests_per_game_test.dart` counts what each phone asks in a whole game against
  `request_budget.json`; `end_night_sweep_test.dart` fails when a card of the night's step is
  clipped, covered or off screen.
- The next screen's art is decoded while the screen before it is up, never waited for:
  each change of screen in `TableChanges` (`frontend/lib/features/game/presentation/shell/table_changes.dart`)
  names what it brings, and `ArtAhead` (`art_ahead.dart` beside it) decodes it, one a frame;
  09's is `EndBoardArt.warm`; `end_board_art_test.dart` fails a file 10 paints at rest that 09 left cold.

**Known and accepted**: a request whose answer was lost but which the server processes later can
land after a newer tap of the same lane; closing that needs a per-phone sequence number on the
server.

Ordering in this layer is model-checked: `docs/dev/models/phone/`.
