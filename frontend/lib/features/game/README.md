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
| Taps out | `frontend/lib/features/game/presentation/outbox.dart` (`Outbox`) | one lane per kind (choose, vote, ready, ack), items keyed to their stage; `LiveGame.tapOf(lane)` says where the lane's tap stands (none, sending, lost, landed) and is all the night board shows of a choose (`NightBoard.choose`), `settledMe` is `/me/` with only the landed ones |
| Sending them | `frontend/lib/features/game/presentation/tap_sending.dart` (`TapSending`) | one tap, sent until the server has it: at once when the line is back, else on a backoff of at most 10 s, with no last try while its stage or turn lasts; "lost" is only what the player is told. When a request goes again is `frontend/lib/core/requests/resending.dart` (`Resending`), which the end board's Leave and Play again share (`TableSendings`, the lobby's README) |
| Requests | `frontend/lib/features/game/data/game_service.dart`, `frontend/lib/features/game/data/stage_requests.dart` | every stage request echoes its `stage`; a choose its prompt's `chosen` |
| Back | `frontend/lib/core/router/back_policy.dart` | one policy for the whole app: a sheet closes first, then the open `BackHandler`, then the screen's rule |
| A newer build | `frontend/lib/features/game/domain/reload_rule.dart` (`mayReloadNow`) | the one place that says when an open app may reload itself |
| The shell | `frontend/lib/features/game/presentation/shell` | `TableShell`, its changes of screen (`table_changes.dart`), the waits (`waits.dart`), 04, 06, 08 (`talk_screen.dart`), 09 (`vote_screen.dart`), who is still to go on 04, 08 and 09 (`waiting_tags.dart`) |
| End board | `frontend/lib/features/game/presentation/end`, `domain/end_*.dart`, `frontend/lib/features/game/domain/outcome_view.dart` | the plan, the reveal (`end_reveal.dart`), "What happened" (`end_story.dart`, `end_night_view.dart`) |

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
- 04, 08 and 09 show who is still to go by name, the same on every phone (`Waiting`, from
  `progress.pending` and `progress.gone`), with one sign: the hourglass on navy wax (`WaitingMark`).
  08: every player's `NameTag` on the board between the deck and My night (`BoardTags`),
  bright with the hourglass, flat and dim when done, torn with "Left" for one who left. 04: a
  tag for each player still to go under the button (`WaitingTags`); while the card is held the button and
  the tags are out of sight and take no press, and the card comes down into their room where they leave it
  low (`HeldFace.readable`, `ScreenFrame.bodyOver`). 09: the end of the player's own row (`VoteSlip.state`);
  where the rows do not all fit and this phone has voted, also tags over the plaque (`TagsToGo`), once they
  fit on two lines.
- `TagPlan` lays the tags out from the names, the room and the text size alone, never from who is
  done: no tag moves when one turns. It fills the lines in seat order; a short name goes up into an
  earlier line's gap where that saves a line. Where the names need more room My night is a lower note, then the tags
  are smaller, then the deck loses its portraits; never is a name cut.
  `NameTag` knows nothing of where it sits; whoever draws it gives its size and state.
- Done on the button is one line, a check and the count, never the navy plate: bare on 04 and 09, on bone paper
  on 08 (a tap takes it back). Nothing says whom anyone
  voted for until the reveal, and the night names no one.
- `screen_table_test.dart` maps every recorded `/me/` to its screen;
  `requests_per_game_test.dart` counts what each phone asks in a whole game against
  `request_budget.json`; `end_night_sweep_test.dart` fails when a card of the night's step is
  clipped, covered or off screen.
- The next screen's art is decoded while the screen before it is up, never waited for:
  each change of screen in `TableChanges` (`frontend/lib/features/game/presentation/shell/table_changes.dart`)
  names what it brings, and `ArtAhead` (`art_ahead.dart` beside it) decodes it, one a frame;
  09's is `EndBoardArt.warm`; `end_board_art_test.dart` fails a file 10 paints at rest that 09 left cold.

A ready and a vote say when they were tapped (`asked`, always rising), so the server refuses a late
copy of an older one. **Known and accepted**: a vote given, moved, and given back to the first name:
the server does not note the tap time of a vote that repeats the stored one, so the move, if it was
held up on its way, still lands over it (`backend/tests/onuw/test_asked.py`, "known hole").

Ordering in this layer is model-checked: `docs/dev/models/phone/`.
