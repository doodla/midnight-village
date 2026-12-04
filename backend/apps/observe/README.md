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
  `device` column, derived from the browser's name, which is dropped), coarse numbers, the
  `renderer` ("skwasm" or "canvaskit") and `isolated` (a boolean).
  8 KB at most (413), not a summary or JSON nested too deep is 400, limited per address
  (`field_summary`, 600 an hour). Each row is stamped to the hour; one statement clears rows
  older than 30 days and all but the newest 2,000. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex prefix>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30, at most 60) merged, for the owner only: 404 unless
  the `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, the report is
  closed to everyone). It says how many summaries were a game's end, and per kind of tap and device each
  leg's median, 90th percentile and worst, and `idle` (taps that started nothing: untimed); per
  phone the screens with the most long frames and the screen changes timed from their cause
  (`uncaused` counts the rest); requests,
  with `setup`, `before` and `wait` where `Timing-Allow-Origin` lets the browser tell;
  cold starts; and `server`: what the server counted of itself
  over 30 days (`counts.totals`): the totals. `by` splits them per
  (commit, renderer, device, `isolated`), no renderer being "unknown", newest first, `groups=N`
  of them (6; at most 12), `groups_left_out` the rest. `commit` and `renderer` pick the summaries
  before `last`; a bad value is 400. No migration. Own allowance (`field_report`, 60 an hour). `FIELD_REPORT_KEY=... just field-report [--commit P]
  [--renderer R] [--groups N]` prints it (`tool/field_report.py`).
- `FieldSummary` (migration 0001): `received_at` (the hour), `commit`, `device`, `body`.
- `ServerCount` (migration 0002): `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`.
  `counts.add(word)` is one statement (this hour's row made or raised; rows older than 30
  days of that word go with it). A game app calls it where something goes wrong that the
  owner should see but the runtime logs keep only an hour: `repair_failed` (a game's lazy
  repair, `backend/apps/onuw/repair.py`). No game, player or table.

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`) and
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`, and
`backend/tests/core/test_open_routes.py` for every route open without an account.
