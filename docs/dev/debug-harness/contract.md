# The debug harness

Whole games driven against a real backend: DEBUG-only server endpoints
(`backend/apps/onuw/debug.py`, `debug_views.py`), the runners in `frontend/test_e2e/`, and
`backend/tools/game_driver.py` for the command line (`game-driver.md`).

## Running it

`just test-harness` (repo root or `frontend/`) boots `just harness-serve`
(`config.settings.harness`: `DEBUG=True`, throwaway database `midnight_village_harness`,
`127.0.0.1:$HARNESS_PORT` or a free port it prints), waits for `/api/health/`, runs
`frontend/test_e2e/` and stops only its backend. Tests read the port from
`--dart-define=HARNESS_PORT`. One process (memory timers); untimed nights allowed.

## The gates

- Every debug endpoint answers 403 and does nothing when `settings.DEBUG` is False, each with
  a rejection test.
- **Hidden information**: other players' roles and the night log reach a client only through
  `debug-state`; never route them through a screen, event or response production can reach.
  The app's own debug code sits behind the const `Env.isDev` (`--dart-define=ENV=dev`; a bare
  build is prod), a second layer, never the only one.

## The endpoints

- **Forced deal**: `POST /api/onuw/lobbies/<code>/start/` with
  `{"debug": {"forced_assignment": {"player_roles": {"<user id>": "Werewolf", ...}, "center": [3 roles]}}}`
  or `{"debug": {"seed": n}}` or both (`POST /api/lobbies/` too: `backend/apps/core/seed.py`).
  The same seed matches card backs and wolf portraits by round across fresh tables.
  Role names TitleCase; cards equal the deck, every player once, else 400.
- **Oracle**: `GET /api/onuw/games/<id>/debug-state/`: `phase`, `current_wave` (0, 1 or 2),
  `center_cards`, `dealt_center_cards`, `players[]` (`user_id`, `display_name`, `is_host`,
  `original_role`, `current_role`, `doppelganger_copied_role`, `team` (`werewolf`, `village`,
  `neutral` for the Tanner), `connected` (a fresh socket row), `ready`, `chosen` per window,
  `token`, `seat`), `night_actions_log` (`wave` is the wake-order group 1 to 4, not the
  window; `made_by_server` for the Drunk's seeded swap), `votes`, `vote_locked`,
  `vote_no_one` (every player a key; a pick counts), `results`, `pending_timers` (this game's timer
  keys without the game prefix, plus `host_handover` while the lobby's is armed).
- **Fire a timer**: `POST /api/onuw/games/<id>/debug-fire-timer/` with `{"key": "wave:1" |
  "wave:2" | "discussion" | "voting" | "look" | "current"}` claims that timer's row and runs
  its job now. `current` is the one pending non-grace timer (400 when there are 0 or more).
  Answers `{"fired": bool, "key": <resolved key>}`; `fired: false` means none was pending,
  which a timeout test treats as a set-up error. Grace and handover cannot be shortened: they
  are real periods set per game.

## Scenarios and runners

The scenarios are the reference games (`docs/later/reference-games.md`, data in
`backend/tests/onuw/data/reference_games.json`). `api_runner_test.dart` replays all of them
through the API and checks the oracle; the `ui_*_test.dart` runners tap the real widget tree
for one phone while the others play through the API and write PNGs. The backend replays the
same games in `backend/tests/onuw/test_reference_games_api.py`.

## Writing a harness test

- Set `HttpOverrides.global = null` (flutter_test otherwise answers every request 400) and
  load the real fonts. A `dart:io` socket sends an `Origin` header matching `ALLOWED_HOSTS`, or
  Channels refuses it.
- Switch the visible player with `AuthNotifier.adoptSession` (no refresh: the server rotates
  refresh tokens); act as other players through the debug client, which sends each player's
  own token and has no `AuthInterceptor`. `DebugTableController.stagedAs` adds the `stage` (and
  a choose's `chosen`) from that player's `/me/`; a refusal throws.
- Assert a phone's rendered card against `original_role` (the held card is hidden until the
  results) and the truth against the oracle.
- A phase a test reads is held by the test: the table's own lengths (`600` for a window only
  the test closes, `0` for a host-driven talk and vote) or a forced deal, never a random one
  (it can end the night at the deal).
- Every wait polls its condition with a bounded timeout (`frontend/test_e2e/harness/time_budget.dart`);
  a "has not happened yet" check inside a real period goes through a `TimeBox`; a "nothing
  arrived" check follows a positive barrier on the same socket, never a sleep; never
  `pumpAndSettle` against a live socket.
