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
  every phone): leaving is seen by the whole table. Those of them with no seat any more (they left the table during the
  game, section 2) are also `progress.left`, absent when there are none. The night has no `progress`.
- **A phone with a choice sends one `choose` per window** (only the Doppelganger may send a second in window 1); a
  phone with nothing to choose (prompt `kind` `none`) sends none and is not waited for to choose. Every answer has the
  same keys and status for every role; only the caller's own part differs. A window's close depends only on the
  taps of the phones with a choice, on who with a team is still at "Who's with you?" (section 5), presence and the clock.
- **Every request names its stage.** A stage-scoped request carries the `stage` `/me/` returned; one for a stage
  that is over is `409 wrong_stage` and does nothing. `asks` names none (section 5).
- **Sending a request twice leaves the game as sending it once did** (section 9).
- **Refusals never depend on a role.** Generic messages and codes (`bad_request`, `wrong_stage`, `already_chosen`).
- **Nothing waits beyond the table's settings.** A stage ends when everyone present has done their part, or at its
  deadline; window 2 never before `night_min_window_seconds`, at most `night_extra_seconds` after its deadline.
  With the table's switch `host_moves_on` no deadline ends anything (below).
  A lost timer, once mended, gives phones 15 s to return.
- **A phone is told, not asked.** When a stage opens, each person's own `/me/` goes to that person's own socket
  group just before the table's event, and a phone that comes back behind the table is sent its own as its socket opens,
  with the results once the game is over (section 8); a tap's answer carries what was stored. A phone reads `/me/`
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
  leave a waiting table, so this never traps.
- **Leaving during a game.** A guest may (`POST /lobbies/<code>/leave/`; the host gets `409`). The game goes on as when a
  grace period ends, but at once, whatever its length and with a line open: their card, a tapped choice and a given
  vote stay. The table hears `lobby_update` and `player_left`, the game `player_presence` false; then every socket they
  have open at this table closes with **4012** (one caught just opening, or opened later, with `4004`). To that game
  they are a stranger from then on (`403`), its results too. **The way back:** while that game runs, a join by the
  same account answers the lobby body with `game` as in `GET /me/table/`: the same seat, card and sign in the game, a
  new `joined_at`, and the stages wait for them again. After it a join is a join; anybody else gets `400 lobby_closed`.
- **A browser that keeps nothing** is a new guest after every reload. It says `"keeps_nothing": true` in `POST
  /lobbies/` and `POST /lobbies/<code>/join/`; left out, or anything else, means it keeps things, and is never refused.
  At a waiting table a guest who joins with the word gets the earliest seat that said it too, of a guest of the same
  name (whatever its case and spaces), whose phone is gone: its line closed, or silent or never opened for 40 s. Same place in the order,
  same token, the host role if it was that seat's; its "Play again" mark is cleared. It needs no free seat. Otherwise
  the join is an ordinary one, as is the second of two at once. The answer and what the table hears are an ordinary
  join's (`host_changed` too if the host's seat moved, `player_left` on an end board still open). The old account is
  treated as one that left: its lines at this table (the lobby's, the newest game's) close with **4004**, and the code
  gives it a seat of its own. A phone that never said the word keeps its seat and role however long it sleeps.
- **Renaming yourself.** `POST /lobbies/<code>/rename/`, `{"display_name"}`, by a new guest's rules, answers the lobby
  body; the table and the caller's other waiting tables hear `lobby_update`. The same name again is a `200` at any
  time and tells nobody. `400 bad_request` (no name, or a bad one), `403 not_in_lobby`, `404 lobby_not_found`, `409
  lobby_in_game` (this table is dealt), `409 in_another_game` (the caller plays in a running game elsewhere).
- **The host takes a friend off.** `POST /lobbies/<code>/take-off/`, `{"user_id", "joined_at"}`, in the lobby or on
  the end board. `joined_at` names that one stay as the lobby body gives it (compared to the millisecond, `Z` or
  `+00:00`): a stay that is over already is a plain `200`, and a friend who sat down anew keeps the seat. It answers the
  lobby body and is a leave in all it does (section 9), with one difference: an absent owner taken off passes the
  table for good to the host who tapped, not to the next in join order. Everyone hears `lobby_update`, then
  `player_left`, the friend too; then every socket the friend has open at this table, on the lobby and on any of its
  games, closes with **4010**; a lobby socket caught just opening closes with `4004`. A phone that was asleep hears no
  `4010`: it learns it from the lobby's `players`, `GET /me/table/` or its lobby socket's `4004`. A game socket opened
  afterwards is let in, as after a leave. No ban: the code lets them in again once the table waits (on the end board
  `400 lobby_closed` until Play again). `400 bad_request` (the host, a practice player, a wrong body), `403
  not_in_lobby`, `403 not_host`, `404 lobby_not_found`, `409 lobby_in_game`.
- **Practice players** (seats the server plays): host-only, waiting tables only; named for village things; never
  host and never drop; a person has them at one table at a time. In a game the server plays them through the same
  requests a phone sends.
- **Settings** are merged per key and only the keys given are validated, so a stored value nobody touches never
  blocks a change. A deck being built is stored card by card; `deal` reports whether it fits.
- **The host moves the game on** (`host_moves_on` in the settings, true or false; absent is false). While true, in the
  look, both windows, the talk and the vote:
  - The clock runs and is shown, and at `deadline` nothing ends, nothing is sent and no new time is given; taps after
    it count. A stage ends when everyone present is done, as ever (window 2 not before its minimum), or when the
    host moves on (`advance-wave`, `end-discussion`, `reveal-votes`), which does all a deadline does.
  - Window 1 always waits for the host, also with the Doppelganger done, gone or in the center; nobody is told which.
  - `lengths` and `/me/` show what is played: `night_extra_seconds` 0. "Never" (0) for
    `disconnect_grace_seconds` or `host_handover_seconds` means that key's default length (25 s, 60 s), so a lost
    phone never holds the table for good; 1 or more is played as stored. What the table stored stays.
- **Tokens** come from a permutation seeded by the table code, kept across play again.

## 3. The deal

No ready check: everyone at the table is dealt in; the Lobby row lock makes a second deal impossible. A refusal is
the reason `deal.ok` reports. A table that older code stored with now-refused timer values is never stuck: the deal
clamps them. Forced deals and seeds are DEBUG only (`403` in production; `docs/dev/debug-harness/contract.md`).

## 4. `GET /onuw/games/<id>/me/`

The caller's own view, the same keys in every phase (`contract_samples/http/game/`). What it holds of the caller
alone: the dealt role (the final role and the night's data only at the results), its own prompt (`picks`: its own
tapped, unconfirmed cards, a key every phone has), its own night results, its own ready flag, its own vote. Of everyone else: names, tokens, seats, and counts. Never a teammate in
a prompt. `night_extra_seconds` is the table's, the same for all in every stage; so is `host_moves_on` (section 2). `404` for an unknown game, `403`
for someone who does not play in it.

**The server's clock.** Every answer the game's own code makes, a refusal too, carries `Server-Now`: the server's time
when the request arrived, in unix seconds with one decimal, rounded down (`Server-Now: 1709844600.3`). A phone counts
down to `deadline` with the latest time it has been told: the `Server-Now` or the `Date` of a `/me/`, or a view's
`stage_started_at`. Its own clock counts only once a `/me/` answered with neither header readable; until a `/me/` answered it
shows no number. `Server-Now` never says how long the work took, so it tells nothing of anyone's play
(`backend/tests/perf/test_header_hides_play.py`).

**Which of two views is newer.** Within a game the stage only moves forward (the look, window 1, window 2, the
talk, the vote, the results) and happens once. Of two views the later (`phase`, `current_wave`) is newer; at the
same stage a read made after it opened is as new or newer. The phone keeps the newest; an older one changes
nothing. The socket's `me` is the same body (one builder, `own_view.me_body`); the one a phone coming back is sent
(section 8, `at`) also goes through the same look-up and the same refusals (`me.read`).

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

**A tapped card counts.** `{"action_type": "pick", "picks", "chosen", "stage", "asked"}` (`asked` required) tells the
server what is tapped, before the `choose`: `200 {"status": "picked", "picks"}`; `[]` takes it back. The newest by
`asked` is kept, unread, and the close reads it as the choose it would have been (a phone gone too; in window 1 a
tapped look is copied and its follow-up is the default). Incomplete, it is a timeout. A `choose` replaces it, whatever
its `asked`; a pick after it is `409 already_chosen`. Until the close it is no choose: no event, no count, no sign of
life, no earlier close.

**Closing.** Window 2 closes when every present phone WITH a choice has chosen (one inside its grace holds it),
never before the minimum, else when the table's extra night time (`night_extra_seconds`: 0 to 60, default 10) after
its deadline is over; until then `deadline` stays and nothing is sent. Window 1 keeps its fixed length. The
host may close any window. With `host_moves_on` no deadline closes one (section 2).

**"Who's with you?" holds the early end.** `POST .../asks/` with `{"open": true}` says the phone's question is open,
`{"open": false}`, once, that it is answered. Every phone says both, whatever its card; the answer is always
`200 {"status": "ok"}` and nothing anywhere says who has a question or is waited for. In the look stage the same word
is `"asks": true` in `POST .../ready/`; a phone whose look ended by its timer sends `open: true` as window 2 opens.
Every choice made, window 2 still waits for an open question of a player with a team: a Mason, the Minion, a werewolf
who is not alone, a Doppelganger who became one. It waits until the answer, the end of that phone's grace, or
`deadline`, never into the extra night time; with no timer, or with `host_moves_on`, until the answer. A phone that said nothing is not waited
for. An answer is final for the
night, one given in window 1 too: an `open: true` after it is the same 200, so a phone answers only for its player. `open: true` is taken in the look stage and the
night, `open: false` in the night (window 1 too); anywhere else `409 wrong_stage`. Not a bool: `400`.

**The first phone back.** When a phone comes back (its socket, or a read if it never opened one) and everyone else's
is away, everyone gone past the grace who had opened the game gets it once more, whatever cards they or it hold.
The look, both windows and the vote then wait for those who still owe their part, never past the stage's own end. The
next one back, with the first still here, gives nobody more. The look and the vote send `progress`; the night sends nothing.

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

**Knock.** When exactly one name is still missing in the talk or the vote (`progress.pending` is that one id), anyone
who is done may knock on that phone: `POST .../knock/` with `player_id` and `stage`. `{"knocked": true}` when it went
out. `{"knocked": false}`, and nothing is sent, when that phone was knocked on less than 5 s ago (whoever did it),
when they are done meanwhile or not the only one missing, or when their phone has no open line. Refused: `409
wrong_stage`; `409 not_ready` for someone not done themselves; `400` for oneself, a practice player or someone not in
this game. A knock is nobody's ready or vote, no sign of life, and moves no clock. No answer, event or page says who
knocked.

## 7. Results and history

`GET .../results/` answers only in the results phase (`403` before, and for someone who did not play, or left the
table during the game): everything there is public once the game has ended. `night_timeline` replays the night over the dealt cards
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
| game | `<phase>.<window>`, in the beat's words (`night.2`, `discussion.0`) | the table is at a later stage than that (`protocol.is_later`: section 4's order) | `me`, the body of `GET /me/` now; at the results then `game_results`, as the table heard it |
| game | `none`: no game loaded | always | the same |
| lobby | `waiting`: for the deal | a game of the table is running and this player is in it | `game_started` |

**At the end** `game_results` follows that `me` and comes before the first beat: `data.results` is the body of
`GET .../results/` now, from the same read as the `me`, for whoever that endpoint would answer (one test,
`results.refusal`). `results.0` brings neither: a phone that has its `me` of the results but not yet the results must
say `none` or an earlier stage to be sent them (today's app says `results.0`, and reads them). They can come twice, from `at` and as the game ends: the second changes
nothing. Results that cannot be built are left out, and the phone reads them (`test_game_socket_at_results.py`).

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

**`knock`:** `player_id`, who is knocked on, to the whole table (section 6).

**`player_left`:** on the game socket it carries `player_id`; on the lobby socket nothing.

**A socket the server closes** says why by its code: `4001` not signed in `4004` no seat at this table (lobby; game: they
left it during that game), `4003` not a player of this game (game), `4010` the host took this player off the table
and `4012` they left it during a game (both; section 2). `4010` and `4012` spare a player who is seated there again by then.

## 9. Sending a request twice

A phone whose answer is lost sends the request again; the game ends as if sent once
(`backend/tests/onuw/test_resend.py`). While the stage is open a resend gets the same answer and stores nothing
(`choose` by `chosen`, `ready` and `asks` the same value, a given vote the same 200, the `seen` ack by `GREATEST`); a `knock`
answers `false`, or knocks again once 5 s have passed. After its
first copy ended the stage it is `409 wrong_stage`. A second `join` is `400 already_in_lobby` (also at a full or dealt
table), a `leave` `400 not_in_lobby` (`404` once the table is gone), a `start` `400 lobby_not_waiting`: the app counts
its resend as done and rereads the table. A second `play-again` is 200 and changes nothing (409 once a game runs).
Very late is a new tap: after "Play again" a `start` deals (403 if the host role moved), after the next game a
`play-again` reopens the table, unless it carries `after_game`.

**Past a deal (`after_game`).** A `leave` or `play-again` may carry this table's newest `game_id`, exactly as
given, or null if the player is not in it. If no longer so, nothing changes: `409 game_dealt`. `404`, `not_in_lobby`
and the host's `403` come first. Left out, nothing is asked. Another type: `400`; an unreadable body: `400`, `415`.

**Past another stay (`joined_at`).** A `leave` may carry the caller's own `joined_at`, compared as a take-off's is
(section 2). If they sit there anew since, nothing changes: `400 not_in_lobby`, before `game_dealt` is asked. Left out,
nothing is asked. Not a time with its zone: `400 bad_request`.

**A late request (`asked`).** A settings `PATCH`, `practice`, `vote` and `ready` may, and a night `pick` must, carry `asked`: when the tap was
made, by that phone's own clock, always rising. The server compares it only with the highest `asked` it judged for the
same thing (in a game: and stage; a `pick`: and `chosen`) from the same player, also one that changed nothing (not one refused for another
reason), never with its own clock and never between two people. An older one changes nothing: `409 stale_request` with
`newest`, always the caller's own number, also when it repeats the vote that stands. An equal one is the same tap and
gets the same answer. The app sends it with every `vote` and `ready`. A phone whose NEWEST tap is answered stale may
send it again above `newest` (the app does, once), as a player's second phone with a clock behind must.

**A request every phone has given up on.** The app waits 20 s in a browser, 10 s on Android; the server's number
follows the longest: 18.5 s since the request arrived (`backend/tests/core/test_too_late.py` ties them). Only
`POST /auth/guest/` and `POST /lobbies/` have it, as a second one makes a second guest or table: past it they change
nothing and answer 503, the app's "Not sent." with "Try again". Raise it before an app waits longer. What can still
make a second one: `backend/apps/core/too_late.py`.

## 10. Accepted tells and limits

- Who taps at night: only a phone with a choice sends a `choose` or a `pick` (product owner, 20 November 2026: a friendly game).
  It shows who had something to choose, never what.
- Window 2 still open after its deadline: somebody still has a choice, or with `host_moves_on` is at "Who's with
  you?" or the host has not moved on; never who or what.
- Only an armed Doppelganger's phone sends a second choose in window 1, and reads `/me/` after her look.
- A choose's answer and a `me` carry the caller's own results, so their size varies with what they learned; the
  `Server-Timing` does not (`backend/tests/perf/test_header_hides_play.py`). Everyone gets a view at the same moments.
- Human tells (thinking time) stay; phones keep sound and haptics identical.
- With practice players, the request that opens a stage waits while the server plays them, one request each
  whatever their cards: its time says how many there are, never what they hold.
- The online count misses people on the home screen.
- Every card move must be logged, a future role's too, or `night_timeline` is null.
