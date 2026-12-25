# apps.onuw: the game on the server

The rules of the game: `docs/specs/onuw/`. What each request and event carries:
`contract_samples/`; who may see what: `docs/specs/onuw/api-contract-v2.md`. How each part works: its module's docstring. Shared
infrastructure (timers, presence, host, lobbies, practice seats): `backend/apps/core/README.md`.
Tests: `backend/tests/README.md`.

## Where the code is

The game service is split by what each part is about. The first nine are layers: a part
imports only the ones before it (`backend/tests/onuw/test_module_directions.py`).

| Module | What it holds |
|---|---|
| `basics.py` | the table's lengths and their defaults, the after-commit helpers, the engine's view of a game |
| `turns.py` | whose turn it is in a window: the acting role, how often a phone has chosen, whether a choose is still owed |
| `readiness.py` | who is here, who is gone, who is done; when a stage may move on |
| `look_stage.py` | the look stage: its length, clock and start |
| `night_window.py` | one window of the night: who acts, timeouts, resolving, storing, the move to the talk |
| `night_flow.py` | the night's loop: when a window opens and when it closes |
| `voting.py` | the talk and the vote, "ready", revealing the votes |
| `game_presence.py` | phones coming and going during a game, the grace period |
| `seats_in_play.py` | a player's seat at the table while the game runs: left, and taken again (what `apps.core` asks) |
| `services.py` | the top: the timer jobs (registered from it by name), the game's presence check and the lobby's current game |
| `knock.py` | a knock on the phone of the only one the talk or the vote still waits for |
| `night_results.py` | what a player is shown of the night afterwards |
| `recovery.py` | rebuilding timers that were lost |
| `repair.py`, `beat.py` | the lazy repair (a lost practice move, lost timers, the sweep), run by `GET /me/` and by the socket's heartbeat; the heartbeat's one statement (row, election, the table's token) |
| `me.py` | one player's own read, every step of `GET /me/` (who may, the repair, the body): for the endpoint, and for a socket that opens behind the table |
| `results.py` | the results of a finished game, and who may read them (`refusal`): one answer for the endpoint and for a socket that opens behind the end |
| `own_view.py`, `groups.py` | each player's own view as a stage opens; the socket group names (the table's, a player's own) |
| `choose_night.py`, `settled.py` | the night's requests (a tapped card, a choice, the prompt, "Who's with you?"); early results |
| `night_asks.py` | who is still at "Who's with you?": the word every phone sends, and when window 2 waits for it |
| `night_picks.py` | cards tapped and not confirmed: how picks are read and kept, and counted at the close |
| `views.py` | HTTP: dealing a game, a player's own page (`GET /me/`), the timer sweep |
| `views_play.py` | HTTP: what a player sends during a game (night choice, vote, ready, a knock, ...) |
| `views_read.py` | HTTP: pages that only read (players, current and recent games, results) |
| `view_helpers.py` | what the views share: the common refusals, reading the stage a request names |
| `consumers.py`, `serializers.py` | sockets (one whose phone says it is behind, `at`, is sent its own view as it opens, and at the end the results after it), payloads |
| `protocol.py` | which stage a tap is aimed at (the token it echoes); which of two stages is later |

The engine (`engine/`) is pure Python with no Django; `backend/apps/onuw/engine/choose.py` reads a `choose`,
`backend/apps/onuw/engine/timeline.py` builds the end board's night, `backend/apps/onuw/engine/decks.py` the automatic decks,
`backend/apps/onuw/engine/validation.py` is the one rule table for every length and seat count.

## Rules that bite here

- **Two windows.** `Game.current_wave` is the window (1 the Doppelganger, 2 everyone else; 0
  the look stage). `RoleDefinition.wave` is the wake-order group, not a window.
- **The dealt card decides who wakes** (and who a Minion sees), plus a Doppelganger who copied
  it; the held card decides who wins.
- **Window 1 lasts exactly `night_doppelganger_window_seconds`** whatever she does (one timer,
  never rescheduled), so its length says nothing about her. Window 2 closes when every present
  phone with a choice has chosen, never sooner than `night_min_window_seconds`, never later than
  `night_extra_seconds` after its shown deadline. Every other stage ends when everyone present
  is done, or at its deadline. The early end of window 2 also waits for an open "Who's with you?"
  (`night_asks.asking`), but only to the shown deadline. The real end is `basics.stage_ends_at`, and only that (a lost
  timer, once mended, gives phones 15 s to return).
- **Whether a clock ends a stage at all is asked in one place**, `basics.clock_ends_stages`: not with
  the table's switch `host_moves_on`. `clock_zero` and `stage_ends_at` are then None, as for a stage
  with no clock, so nothing sets or rebuilds a timer; the stage jobs ask too (`services._end_stage`),
  for a timer another build set. Window 1 then waits for the host (`night_window.closes_when_done`).
  Lengths are read as played (`validation.as_played`: a grace or handover of 0 is then the default).
  Never test the setting itself anywhere else.
- **"Gone" starts at the last sign of a phone, and the first one is the deal.** The deal stamps
  every person as away (`readiness.deal_stamp`); opening the game's socket clears it. Someone who
  has not opened the game is gone like a dropped phone: after
  `disconnect_grace_seconds` if their phone had no fresh socket at the deal, on the lobby or any of its
  games (one timer for
  them all, `<game>:grace:deal`), else after `ONUW_PRESENCE_STALE_SECONDS` more
  (`<game>:grace:deal-here`): a line that went quiet just before the deal is noticed no sooner.
  Until then nothing treats them differently. A phone with no socket yet that reads `GET /me/`, taps Ready
  or votes is here for now (`readiness.note_life`): its stamp moves to `ONUW_PRESENCE_STALE_SECONDS` plus one beat
  ahead (written at most once a beat), and its grace period starts there; `PlayerRole.asked["read"]` holds that
  stamp, which tells it from a drop. A night choice is no such sign: only some cards have one, and the
  table is told who is gone. Nor, in window 1, is a read while that stamp still runs: only the Doppelganger's phone
  reads after its choice. So a tool whose players open no socket sets the grace period to 0 (with
  `host_moves_on` that means the default length, not never). The
  lobby's socket is asked at the deal only: every phone closes it when the game starts. One who leaves the
  table during the game is gone at once, whatever the grace period: `PlayerRole.asked["no_seat"]` (`seats_in_play.py`),
  cleared when they join again. Ask `PlayerRole.at_the_table()` who may read or play the game.
- **A tapped card counts at the close, and nobody can tell before it.** `night_picks.count_at_close` is the
  one reader of a stored pick, and writes every row whoever tapped. A pick sets no `has_acted`, sends
  nothing, logs nothing and is no sign of life. One stored for an earlier `chosen` is never read: a build
  without picks takes a choose and leaves the pick in the row.
- **"Who's with you?" is the same work for every card.** Every phone's word is stored and answered alike in
  `PlayerRole.asked["asks"]`; only `night_asks` reads it. A request that settles nothing never sets the window's
  timer again (`night_flow._advance_if_ready`, `changed`): a sleeper could tell that from a slow choice.
- **Nothing per player goes on the game's group.** A window opens with one group event; each
  player's own view goes on their own group only (`own_view.py`, `groups.py`). A vote pick sends
  no event (from a player who was gone, the count: they are back); a lock sends the count and who is
  still pending (`progress`), never whom anyone chose.
- **Every caller does the same work.** A refusal never depends on the role, and
  `choose_night.submit_choose` runs the same steps for every role (the Doppelganger's look
  resolving in her request is the one difference: an accepted tell, contract section 10). The
  live `Server-Timing` header carries no counts and a rounded total
  (`SERVER_TIMING_DETAIL` off in `backend/config/settings/base.py`) for this reason.
- **Every stage request names its stage** (`protocol.require_stage`): a late tap or a host
  request for a stage that is over is 409 `wrong_stage` and stores nothing.
- **Randomness is seeded from the game seed** (the server's Drunk swap; by seat, so a replay with
  other accounts draws the same: the Doppelganger look and practice players' picks) and logged.
- **Timer job names never change** (`night_window`, `card_look`, `discussion_deadline`,
  `voting_deadline`, core's `grace_expired`, `presence_check`, `host_handover`): a job queued by
  the previous build runs here. A new job is scheduled only when its setting is on (the `card_look`
  timer only when `card_look_seconds > 0`), so an old instance never gets one it cannot run.
- **A stage every phone had left waits for those behind.** Coming back asks again whether the stage can
  end, and the first phone back may owe nothing with friends seconds behind it. So everyone gone who had opened
  the game, by socket or by reading, first gets one more grace period (`_wait_again_for_those_behind` in
  `game_presence.py`): in the look, the night and the vote whenever nobody else was here, whoever owes what (at
  night a wait given only when it is needed would tell a card); in the talk when it would end. One back inside its own
  grace period gives it once (`readiness.waited_again`), so a phone that comes and goes holds nothing for good.
  The host's handover still counts from when they left (`readiness.left_at`).
- **A finished grace period is dealt with once.** After its timer has fired and the count was
  sent, `PlayerRole.asked["gone"]` holds that drop's `disconnected_at`, and `ensure_timers` plans
  no timer for it again; a firing that was lost, failed or could not send leaves no such note and
  is planned at the next read or beat. A stage that should have ended is still closed
  (`recovery._drops_to_time`).
- **Practice players** are played through the functions a phone's request calls
  (`practice.py`), never make anyone wait, and nothing they pick is sent to anyone.
- **Leaks**: `backend/tests/privacy/test_two_deals.py` and `test_two_deals_viewers.py` play two
  games that differ only in what a seat must not know and compare every byte that seat is told
  (`seen_by(seat)` in `two_deals_viewers.py`); `backend/tests/onuw/test_payloads_no_leak.py`
  sweeps five seats' payloads for foreign role names; `test_module_directions.py` holds the
  layer order above.

## Debug affordances (DEBUG only)

`debug.py` and `debug_views.py`, all 403 in production, each with a rejection test. Full docs: `docs/dev/debug-harness/`.
