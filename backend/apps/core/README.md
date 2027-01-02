# apps.core: shared table infrastructure

Lobbies, sign-in, sockets, presence, host handover, play again, tokens, practice seats and
durable timers: the parts any game uses. What each request and event carries:
`contract_samples/`; who may see what: `docs/specs/onuw/api-contract-v2.md`. How each part works: its module's docstring. The game:
`backend/apps/onuw/README.md`. Running on Vercel: `docs/dev/deploy-vercel.md`.

## Where things are

| Module | What it holds |
|---|---|
| `games.py` | how a game plugs in: `GameHooks` per `Lobby.game_type`, registered from `AppConfig.ready` (ONUW: `backend/apps/onuw/hooks.py`) |
| `lobbies.py` | joins (a person past the table's own number raises it, up to `max_players`: `one_more_seat`), play again, where am I (`current_table`), the lobby's number (`told_body`, `bump_rev`) |
| `keeps_nothing.py`, `take_over.py` | the seats whose browser keeps nothing, noted in `Lobby.asked`; such a friend, back as a new guest of the same name, gets their own seat (their phone gone, the table waiting), and the old account's open lines there close (4004) |
| `rename.py` | a player's own new name at a waiting table |
| `leaving.py` | a member goes: their own Leave or the host's take-off, one shared body; a take-off (4010), and a Leave during a game (4012), then closes their open sockets on the lobby and all its games |
| `coming_back.py` | the way back into a running game they left |
| `host.py` | host handover and the owner leaving: the table goes to the next in join order, or to the acting host who took the owner off |
| `again.py` | the end board's "Play again" marks and leaves, told on the finished game's socket (`GameHooks.end_board`) |
| `consumers.py`, `middleware.py` | the lobby's socket (a phone that says it still waits, `at=waiting`, is told of a running game as it opens), and what the game's socket shares with it (`TolerantJsonWebsocketConsumer`); who a socket is, and what its address says |
| `presence.py`, `online.py` | socket rows with heartbeats (a frame to the phone every 5 s, database work every 15 s); the players-at-tables count |
| `timers.py`, `queue_worker.py` | durable timers (`ScheduledTimer`) and the Vercel Queues subscriber |
| `effects.py`, `channel_layer.py` | every message to a table, sent after the commit, one batch per call: one that cannot be sent is logged and the tap still answers as done; a quiet connection stays open; a silent Redis is waited for 4 s at most, then 1 s for the next 10 s (`Patience`), 8 s in all from one request, 2 s from a cancelled connection (`hurry`) |
| `loop_calls.py` | the only `async_to_sync` our code uses: it never waits for an event loop that has ended |
| `practice.py`, `tokens.py`, `seed.py` | practice seats; the ten seat tokens; a seeded table (DEBUG) |
| `auth.py`, `throttles.py`, `asked.py`, `after_game.py` | renewing a sign-in; request limits; a late tap never overwriting a newer one, nor acting on a later game |
| `parsers.py`, `converters.py`, `frames.py`, `server_timing.py`, `server_now.py`, `health.py` | bodies and table codes that cannot crash the server; no writes from a socket frame; the timing header; the header with the server's time (`Server-Now`); the deep health check (a failed database adds one word: `slow`, `slow_query`, `refused` or `error`) |
| `too_late.py` | a request every phone has given up on makes no second guest or table (contract, section 9) |

## Rules that bite here

- **Core imports no game app** (`backend/tests/core/test_core_stays_game_agnostic.py`).
- **Lock order**: Game, PlayerRole, Lobby, LobbyMember; a join and a rename take the User row (`no_key`) before
  Lobby. Host code takes Lobby then LobbyMember, never a Game or PlayerRole lock while holding
  them, and runs after the game's presence transaction commits. A Leave during a game, and the way back, lock the
  game first (`seats_in_play.py`). Only a table that
  closes locks its games after the Lobby, and a take-off deletes the friend's game socket rows
  under it: the games are all over.
- **Who shows as here at a table** (`lobbies.connected_members`) is the picture only: a friend who has just sat down
  shows as here before their line opens (`lobbies.line_awaited`). The host's role and a take-over ask for a line.
- **Several socket rows of one user are locked by id first** (`presence.locked`),
  then changed: two that took them in opposite orders would each wait for the other.
- **How long an absent host keeps the role** is the table's length as its game plays it
  (`host.handover_seconds`, `GameHooks.handover_seconds`).
- **Every host-only check calls `Lobby.is_host(user_id)`** (the effective host: `acting_host`,
  else the owner `host`, who never changes).
- **Telling is the bump**: a lobby body told to anyone because of a change is built by
  `lobbies.told_body` (raises `rev`, then re-reads the row under its lock); a change told without
  a body bumps alone. A refused request bumps nothing.
- **A job that fails raises**, so `timers.fire` rolls back and the row survives for a retry.
- **Under the memory timer backend run one process** (dev, tests, harness): its timers are
  threads.
- **What a socket leaves while open is undone in `tidy_steps`**, never in `disconnect`, which only
  a phone that leaves reaches: every ending runs the steps, once, and one that fails does not
  stop the next (`backend/tests/onuw/test_sockets_tidy_up.py`).
- **Received frames are read-only by default** (`frames.py`). Only a negotiated game command
  can enter the corresponding authenticated POST view through `backend/apps/onuw/socket_actions.py`.
- **The live `Server-Timing` header says only the connection time and a rounded total**:
  round-trip and message counts can depend on other players' hidden moves
  (`backend/tests/perf/test_header_hides_play.py`; full detail only with `SERVER_TIMING_DETAIL`).
- **`Server-Now` is the time the request arrived**, never the time the answer left: that would tell
  how long the work took (the same test). Its middleware stands first.
- **Sign-in**: a phone unused for up to 90 days is still signed in; each renewal starts them again. A rotated refresh token is not blacklisted (`BLACKLIST_AFTER_ROTATION = False`),
  so a renewal whose answer was lost works when sent again; an account that is gone is 401
  everywhere, the refresh included (`backend/tests/core/test_auth.py`).
- **Practice players** are accounts whose username starts with `practice-` (no phone can sign in
  as one). They never host or hold a table open alone, and a person has practice players at one
  table at a time (`practice.clear_elsewhere`), so accounts never pile up with no sweep.
  `settings.practice` is written only by `POST .../practice/`.
- The players-online number counts sockets, so it is "players at tables", not people on the
  home screen.
