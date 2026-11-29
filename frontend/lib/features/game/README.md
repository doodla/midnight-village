# The game: data layer and screens 04 to 10 (`frontend/lib/features/game`)

The screens are specified in `docs/specs/frontend/first-time-play.md` and
`docs/specs/frontend/end-board.md`; the app's rules in `frontend/docs/app-rules.md`; the server's
bodies in `docs/specs/onuw/api-contract-v2.md`. How each part works is in its doc comments.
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
| The shell | `frontend/lib/features/game/presentation/shell` | `TableShell`, the waits (`waits.dart`), 04, 06, 08 (`talk_screen.dart`), 09 (`vote_screen.dart`) |
| End board | `frontend/lib/features/game/presentation/end`, `domain/end_*.dart`, `frontend/lib/features/game/domain/outcome_view.dart` | the plan, the reveal (`end_reveal.dart`), "What happened" (`end_story.dart`, `end_night_view.dart`) |

## Rules that bite here

- `domain` imports the night models from `frontend/lib/design_system/night` and `faces`;
  nothing in `design_system` imports a feature.
- A game screen is built only from a `/me/` of its own phase: while the table names a later
  phase, the screen shows its ground empty until its own `/me/` lands.
- Riverpod's own retry is off on the notifier (`noRetry`): it retries itself, and a rebuild
  would drop the taps in flight.
- Only Leave exits a game: Back on 04 to 10 does nothing. `frontend/test/features/back_test.dart`
  presses Back on every screen the table can name, so a new screen fails until its rule is stated.
- Nothing on 08 says who is ready; nothing on 09 says who locked until the reveal.
- `screen_table_test.dart` maps every recorded `/me/` to its screen;
  `requests_per_game_test.dart` counts what each phone asks in a whole game against
  `request_budget.json`; `end_night_sweep_test.dart` fails when a card of the night's step is
  clipped, covered or off screen.
- The next screen's art is read and decoded while the screen before it is up, never waited for:
  09 warms the end board's (`frontend/lib/features/game/presentation/end/end_board_art.dart`, `EndBoardArt.warm`); `end_board_art_test.dart`
  fails a file a 10 state paints at rest that 09 did not warm.

**Known and accepted**: a request whose answer was lost but which the server processes later can
land after a newer tap of the same lane; closing that needs a per-phone sequence number on the
server.

Ordering in this layer is model-checked: `docs/dev/models/phone/`.
