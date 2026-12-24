# Midnight Village — the ONUW server API

Who may see what, and when, and the rules every answer keeps. The bodies themselves (every key, every situation)
are `contract_samples/` (`index.json` lists them), recorded from the real server by `just samples`: where a sample
and this page disagree on a shape, the sample is right. Endpoints and their code: `backend/apps/onuw/README.md`
(the game) and `backend/apps/core/README.md` (tables, presence, timers). Rules of the game: the rest of
`docs/specs/onuw/`.

All paths are under `/api/` (core) or `/api/onuw/` (the game). Errors are `{"detail": ...}`, most with a machine
`code`. Lock order is **Game → PlayerRole → Lobby → LobbyMember**; every socket send and timer change runs after
commit.

## 1. Principles the API keeps

- **Who is pending, never what anyone picked.** While the look, the talk or the vote runs, the table learns how many
  have looked, are ready or have locked in and who the stage still waits on (`progress.pending`: player ids in seat
  order, the same on every phone; practice players and players gone past the grace period never in it). The owner,
  8 December 2026: wherever readying or voting is a thing, everyone must see who is pending. Everyone looks,
  readies and votes, so the list tells no card; a pick or a changed vote does not show. Who left past the grace
  period, or has not opened the game that long after the deal (a phone that was connected to the
  lobby or its last game at the deal: 40 s longer, as for one that drops silently; one whose socket
  has never opened: 40 to 55 s longer, from its last read, Ready or vote; a `choose` does not count, as only some cards
  send one, nor in window 1 does a read before the last one's time is up), is `progress.gone` (player ids in seat order, the same on
  every phone): leaving is seen by the whole table. The night has no `progress`.
- **A phone with a choice sends one `choose` per window** (only the Doppelganger may send a second in window 1); a
  phone with nothing to choose (prompt `kind` `none`) sends nothing and is never waited for. Every answer has the
  same keys and status for every role; only the caller's own part differs. A window's close depends only on the
  taps of the phones with a choice, presence and the clock.
- **Every request names its stage.** A stage-scoped request carries the `stage` `/me/` returned; one for a stage
  that is over is `409 wrong_stage` and does nothing.
- **Sending a request twice leaves the game as sending it once did** (section 9).
- **Refusals never depend on a role.** Generic messages and codes (`bad_request`, `wrong_stage`, `already_chosen`).
- **Nothing waits beyond the table's settings.** A stage ends when everyone present has done their part, or at its
  deadline; window 2 never closes before `night_min_window_seconds`.
- **A phone is told, not asked.** When a stage opens, each person's own `/me/` goes to that person's own socket
  group just before the table's event, and a phone that comes back behind the table is sent its own as its socket opens
  (section 8); a tap's answer carries what was stored. A phone reads `/me/`
  only when what it holds is behind what it hears.

## 2. Tables (core)

- **The table's number, `rev`.** Starts at 0 and only rises; every change the table is told about raises it by
  one, in commit order; a read carries the number of the row it read. **The phone's rule:** show a lobby whose
  `rev` is equal to or higher than the newest shown; never a lower one. Equal is not identical (presence follows
  time; a read may show content newer than its number), so "equal" must never become "skip". A `host_changed`
  counts as shown at its `rev`, and one lower than the newest shown is ignored. A body with no `rev` (an older
  server) is shown and leaves the newest as it is. The number belongs to one table (`code` with `created_at`).
- **What the table shows everyone.** The deck it would deal (`deck_cards`) is face up for every viewer: which roles
  are in the game is public. `deal.ok` is exactly whether the deal would be accepted now, so the phone holds no
  deck-size rule. `players[].connected` stays true through `disconnect_grace_seconds`.
- **One table at a time.** A member of another waiting table gets `409 already_at_table` with its code; anyone may
  leave a waiting table, so this never traps. A second `leave` answers `not_in_lobby`, which the app counts as left.
- **Practice players** (seats the server plays): host-only, waiting tables only; named for village things; never
  host and never drop; a person has them at one table at a time. In a game the server plays them through the same
  requests a phone sends. An app that knows nothing of them shows ordinary players.
- **Settings** are merged per key and only the keys given are validated, so a stored value nobody touches never
  blocks a change. A deck being built is stored card by card; `deal` reports whether it fits.
- **Tokens** come from a permutation seeded by the table code, kept across play again.

## 3. The deal

No ready check: everyone at the table is dealt in; the Lobby row lock makes a second deal impossible. A refusal is
the reason `deal.ok` reports. A table that older code stored with now-refused timer values is never stuck: the deal
clamps them. Forced deals and seeds are DEBUG only (`403` in production; `docs/dev/debug-harness/contract.md`).

## 4. `GET /onuw/games/<id>/me/`

The caller's own view, the same keys in every phase (`contract_samples/http/game/`). What it holds of the caller
alone: the dealt role (the final role and the night's data only at the results), its own prompt, its own night
results, its own ready flag, its own vote. Of everyone else: names, tokens, seats, and counts. Never a teammate in
a prompt. `404` for an unknown game, `403` for someone who does not play in it.

**Which of two views is newer.** Within a game the stage only moves forward (the look, window 1, window 2, the
talk, the vote, the results) and happens once. Of two views the later (`phase`, `current_wave`) is newer; at the
same stage a read made after it opened is as new or newer. The phone keeps the newest; an older one changes
nothing. The socket's `me` is the same body (one builder, `own_view.me_body`); the one a phone coming back is sent
(section 8, `at`) also goes through the same look-up and the same refusals (`me.read_me`).

## 5. The night

**The look stage.** With `card_look_seconds > 0` the deal opens no window; looking is one way (`ready: false` is
`400`). The night opens when everyone not gone past grace has looked, at the deadline, or on the host's advance.

**Windows.** Window 1 is the Doppelganger's (only when she is in the deck); window 2 everyone else's. A window opens
with ONE group event, the same for every phone, with each person's own view just before it. `valid_targets` is the
same board for everybody; `shapes` says which picks would do something. How picks are read: the table "How the server reads a
choose" in section 3 of `docs/specs/frontend/first-time-play.md`. Picks that mean nothing are no error:
the close applies the role's default (`made_by_server`).

**Answers.** Every choose answers `200` with the caller's own `night_results` exactly as `/me/` would list them and
its `chooses_left`. `chosen` names the prompt it answers: lower than the server's count is a resend (the same 200,
nothing stored), equal a new choose, higher `400`.

**Closing.** Window 2 closes when every present phone WITH a choice has chosen (one inside its grace holds it),
never before the minimum, else at its deadline. A phone with nothing to choose is never waited for. Window 1 keeps
its fixed length. The host may close any window.

**Own results.** Role names are canonical; a center look names each card's place (`center_indices`); a default
because nothing chosen meant anything carries `nothing_chosen`. **A settled result is listed before the close**,
exactly the entry the close then writes: one no earlier step in the window can change (`settled_at_choose`, decided
from the roles, never from who holds what). From the choose: the Seer, the Robber, the Troublemaker, the Drunk, a
lone Werewolf's center look, and the Doppelganger's follow-up as any of these. From the turn's opening: the teams.
Only the Insomniac waits for the close. A window-2 choose cannot be changed, so a shown result is never taken back.
The phone acks how many results it has shown (`POST .../night-results/seen/`, monotonic).

## 6. The talk and the vote

**Talk.** `ready` toggles "ready to vote"; the talk ends when every present player is ready, on the host's end, or
at the deadline.

**Vote.** `target_player_id` null is a vote for no one. `lock: false` picks (sends no event, or `progress` if the
table had been told this player is gone), `lock: true` gives the vote (sends `progress`).
Once given, another given vote replaces it silently (or that same `progress`, also when the same vote is tapped again);
a pick is `409 vote_locked`. Votes are
revealed when every present player has given one, at the deadline, or on the host's reveal. Every stored pick
counts, given or not. The results body rides on `game_results`, public at the end, so nothing is asked for the end
board.

## 7. Results and history

`GET .../results/` answers only in the results phase (`403` before, and for someone who did not play): everything
there is public once the game has ended. `night_timeline` replays the night over the dealt cards
(`backend/apps/onuw/engine/timeline.py`); it is null and logged whenever it cannot be built, and the rest still
shows. History (`recent-games`, `current-game`) is the caller's own.

**The end board's marks.** Each results player carries `again` (their "Play again" mark on this game) and `left`
(no longer at the table); both are public. A member of a table whose newest game is finished sets or clears only
their own mark (`POST /lobbies/<code>/again/`, `{"again": bool}`; the same value twice is one change); a stranger
gets `403 not_in_lobby` and a table waiting or in a game `409 wrong_stage`. The mark answers one game, so the next
deal clears it. A change and a leave from the finished game are told on its socket (`again_mark`, `player_left`:
the `player_id` and, for a mark, the value).

## 8. Socket events

Every event the table hears is a count, a window number, public identity or the end of the game. Every consumer
drops an event type it does not know, so an older instance never closes a socket over a newer event.

**`me`: a player's own view,** sent when a stage opens, first in the batch, to each person of the game; never within
a stage, but for a phone that comes back behind the table (`at`, below). It goes ONLY to that player's own group (`game_<id>_player_<user id>`), and the game socket forwards it only
to a socket signed in as that `player_id`; nothing of one player's is ever on the game's group
(`backend/tests/onuw/test_own_view.py`, `test_contract_privacy.py`). A view that cannot be built is left out and
the table's events still go; the phone then reads `/me/`.

**`at`: where the phone was,** which it may add to a socket's address as it opens it, so the news comes on the line
that just opened and not by a read on one that may be dead. What it is sent comes before the first beat, to that
socket alone, and is a message it knows already.

| Socket | `at` | Sent when | Message |
|---|---|---|---|
| game | `<phase>.<window>`, in the beat's words (`night.2`, `discussion.0`) | the table is at a later stage than that (`protocol.is_later`: section 4's order) | `me`, the body of `GET /me/` now |
| game | `none`: no game loaded | always | the same |
| lobby | `waiting`: for the deal | a game of the table is running and this player is in it | `game_started` |

This `game_started` comes whatever stage that game is in, the talk or the vote too: a phone must not take it for the
start of the night. It can come twice, once for `at` and once from the deal itself: the same `game_id` again changes nothing.

Anything else (no `at`, an unknown one, two of them) is answered with nothing: the socket opens as it does without it.
The socket has joined its groups before it looks, so a stage or a deal that comes meanwhile is heard as an event; the
phone keeps the later of two views (section 4), whatever order they come in. A view that cannot be built is left out,
and the beat then tells the phone to read. Whether anything is sent depends on the stage and on who is in the game,
never on a card (`test_game_socket_at.py`, `test_lobby_socket_at.py`, the two-deals tests).

**`beat`: the heartbeat,** sent by each socket to its own phone as it opens and every `every` seconds (5; the token is
read anew every 15), the same bytes for every socket of one table, nothing about anyone
(`test_contract_privacy.py` pins the keys). A phone behind the token on it reads once, so a frame lost on a live
socket costs one read, never a stuck screen. The work beside it, every 15 s, also runs the game's lazy repair.

**`player_left`:** on the lobby socket it carries `username`; on the game socket it carries `player_id`.

## 9. Sending a request twice

A phone whose answer is lost sends the same request again; the game ends as if it was sent once
(`backend/tests/onuw/test_resend.py`). While the stage is open a resend gets the same answer and stores nothing
(`choose` by `chosen`, `ready` the same value, a given vote the same 200, the `seen` ack by `GREATEST`); after
its first copy ended the stage it is `409 wrong_stage`. For `join`, `leave` and `start`, whose second answer
differs, the app treats the answer to its own resend as success and reads the table again.

**A late request (`asked`).** A settings `PATCH`, `practice`, `vote` and `ready` may carry `asked`: when the tap was
made, by that phone's own clock, always rising on that phone. The server compares it only with the highest `asked`
it judged for the same thing (in a game: and stage) from the same player, also one that changed nothing (not one
refused for another reason), never with its own clock and never between two people. An older one changes nothing:
`409 stale_request` with `newest`, always the caller's own number, also when it repeats the vote that stands. An
equal one is the same tap again and gets the same answer. The app sends it with every `vote` and `ready`. A phone
whose NEWEST tap is answered stale may send it again above `newest` (the app does, once). The limit: `asked` is
keyed by player, not phone, so a second
phone with a clock behind is answered stale until it sends above `newest`.

**A request every phone has given up on.** The app names the limit (`frontend/lib/core/api/`): in a browser it waits
20 s for a request with a body, on Android 10 s. The server's number follows the longest: 18.5 s since the request
arrived (`backend/tests/core/test_too_late.py` ties them), and nothing waits for it. Only `POST /auth/guest/` and
`POST /lobbies/` have it, as a second one makes a second guest or table: past it they change nothing, tell nobody and
answer 503, the app's "Not sent." with "Try again". An app that is to wait longer raises the server's number first; until
then it gets that same 503. One that waits less, as Android does, can still make a second one between its own wait and
18.5 s. Also left: a slow commit, a lost answer, and the time before the server's clock starts (a slow upload, a server
that is still starting).

## 10. Accepted tells and limits

- Who taps at night: only a phone with a choice sends a `choose` (product owner, 20 November 2026: a friendly game;
  a sleeper is never asked to act or waited for). Someone watching can tell who had something to choose, never what.
- An armed Doppelganger's phone is the only one that sends a second choose in window 1, and reads `/me/` after her look.
- A choose's answer and a `me` carry the caller's own results, so their size varies with what they learned; the
  `Server-Timing` does not (`backend/tests/perf/test_header_hides_play.py`). Everyone gets a view at the same moments.
- Human tells (thinking time) are out of the server's reach; phones keep sound and haptics identical.
- With practice players, the request that opens a stage waits while the server plays them, one request each
  whatever their cards: its time says how many there are, never what they hold.
- The online count misses people on the home screen.
- The timeline assumes every card move is logged; a future role that moves cards outside the log must log its
  moves, or `night_timeline` is null.

## 11. `POST /repeat/`: a request again, past a dead line

**Why.** After a phone's line drops and is back, its browser can hold on to the dead connection: taps and reads on it
hang for 10 to 21 s. A request in the browser's other credentials mode opens a new connection, but only one that
needs no preflight, so none with an `Authorization` header or `application/json`.

**When the app may use it.** Only to repeat a request it already sent, after its line was lost and is back; once per
tap; never because the server is slow (a second copy makes a slow server slower).

**Its limit.** The connection a repeat opens stays open and dies with the rest at the next drop. Measured in Chromium
behind a line that was cut: 0.05 to 0.11 s at a page's first drop, 10.1 s at its second, also after 200 quiet seconds.

**The envelope.** `POST /api/repeat/`, `Content-Type: text/plain`, credentials included, at most 8 KB of JSON:
`{"token": <access token>, "method": "GET", "path": "/api/onuw/games/<id>/me/", "body": null}`. The server takes the
ordinary request out of it and handles that one (`backend/apps/core/repeat.py`): same answer, same headers, same limits.

| May be repeated | `body` |
|---|---|
| `GET /lobbies/<code>/`, `GET /onuw/games/<id>/me/`, `GET /onuw/games/<id>/results/` | `null` or left out |
| `POST /onuw/games/<id>/ready/`, `POST /onuw/games/<id>/vote/` | the first request's own, with its `asked` |

**Its own refusals,** in this order; every other answer is the ordinary request's:

- `400 bad_request`: not `text/plain`, too large, or not a JSON object.
- `401`: no token in it. The cookies and the `Authorization` header around the envelope are dropped unread: the browser
  sends this request from any site, so it never acts as whoever is signed in there.
- `400 bad_request`: `method` or `path` is not text.
- `400 not_repeatable`: anything off the list, whether it exists or not, and a `ready` or `vote` without `asked`. The
  first request may still arrive; the app shows what it would without this address.

Only this address answers `Access-Control-Allow-Credentials: true`, to the app's own origins, on refusals too. It sets
no cookie. A new entry on the list (`REPEATABLE_REQUESTS`, `backend/config/settings/base.py`) must be harmless twice.
