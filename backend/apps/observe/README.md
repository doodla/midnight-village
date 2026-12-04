# apps.observe: what the live app measures of itself

The phones' own speed, kept so the owner can read it without copying anything
(`docs/dev/deploy-vercel.md`, "Seeing the live app"). No game logic; imports only
`apps.core.throttles` and `apps.core.wire`.

- `POST /api/observe/summary/` (`views.SummaryView`): one summary from the app's quiet field
  recorder (`frontend/lib/core/perf/field_summary.dart`): at each game's end, and of the play
  before a tab was hidden. As `navigator.sendBeacon` sends it: `text/plain`, JSON inside, no
  account. `summary.clean` keeps only its known shape, and only labels whose every word is in
  the closed lists of `vocabulary.py` (the app's screens, controls and socket events, and this
  server's own routes with ids as `·`). Of the phone it keeps the kind ("android chrome", in the
  `device` column, derived from the browser's name, which is dropped), a few coarse numbers, and
  in `env` the `renderer` ("skwasm" or "canvaskit"; any other word is dropped), `isolated` (whether
  the page was cross-origin isolated: a boolean, else dropped) and `path_kind` (which build's link
  opened the page: one of "default", "next", "next-msaa", "classic"; any other word is dropped and
  the summary kept). `path_kind` is a fixed word, never the page's own path: a table's link is
  `/join/<code>`, and no code may reach a row. This is how the app already keeps "paths without
  ids" (`field_summary.dart` sends only a route's shape; here a closed list). The app sends
  `renderer` today; `isolated` and `path_kind` are accepted ahead of it, and absent until it
  does.
  8 KB at most (413), not a summary or JSON nested too deep is 400, limited per address
  (`field_summary`, 600 an hour: a room of tables shares one). Each row is stamped to the hour
  (the database's clock); one statement clears rows older than 30 days and all but the newest
  2,000. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex prefix>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30, at most 60) merged, for the owner only: 404 unless the `X-Field-Report-Key` header is the
  `FIELD_REPORT_KEY` setting (an environment variable; unset, the report is closed to
  everyone). It says how many summaries were a game's end, and per kind of tap and device each
  leg's median, 90th percentile and worst, and `idle` (taps that started nothing: untimed); per
  phone the screens with the most long frames and the screen changes timed from their cause
  (`uncaused` counts the rest: `none`, or `older build`, from before `cause_within_ms`); requests,
  with `setup`, `before` (a preflight) and `wait` where `Timing-Allow-Origin` lets the browser tell;
  cold starts; and `server`: what the server counted of itself
  over 30 days (`counts.totals`). Those are the totals of the whole window. `by` splits the same
  window into groups, one per (commit, renderer, device) seen, plus `isolated` and `path_kind`
  when a summary sent them; a summary with no renderer is "unknown" (an older build). A group
  has `summaries`, `at_game_end`, `first`, `last` (hours), and `taps`, `screens`, `changes`,
  `uncaused`, `requests`, `cold` over its summaries alone (10 rows a part, 3 latest cold starts).
  Newest group (the one that sent last) first; `groups` is how many there were, `by` holds at
  most `groups=N` of them (6; at most 12) and `groups_left_out` counts the rest.
  `commit` (a hex prefix) and `renderer` (`skwasm`, `canvaskit`, `unknown`) choose the summaries
  before `last` is taken, so `last=N` is the last N of that build; `filter` echoes them; anything
  else is 400. No new column or migration: the renderer is read from the stored `body.env`. Its own allowance (`field_report`, 60 an hour).
  `FIELD_REPORT_KEY=... just field-report [--commit P] [--renderer R] [--groups N]` prints it
  (`tool/field_report.py`): the totals, then a line per group ("build 14ac810 · skwasm (own
  thread) · android chrome: 3 summaries (1 at game end), 4 Dec 01h to 02h (UTC)") with its taps
  and screens.
- `FieldSummary` (migration 0001): `received_at` (the hour), `commit`, `device`, `body`.
- `ServerCount` (migration 0002): `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`.
  `counts.add(word)` is one statement (this hour's row made or raised; rows older than 30
  days of that word go with it). A game app calls it where something goes wrong that the
  owner should see but the runtime logs keep only an hour: `repair_failed` (a game's lazy
  repair, `backend/apps/onuw/repair.py`). No game, player or table.

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`), and the app's
own summary in `contract_samples/app/field_summary.json` (written by the app's test; the server's
test keeps all of it). Tests: `backend/tests/observe`, and `backend/tests/core/test_open_routes.py` for every
route open without an account.
