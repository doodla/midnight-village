# apps.observe: what the live app measures of itself

The phones' own speed, kept for the owner (`docs/dev/deploy-vercel.md`, "Seeing the live app").
No game logic; imports `apps.core.throttles` and `apps.core.wire` only.

- `POST /api/observe/summary/` (`views.SummaryView`): one summary from the app's field
  recorder (`frontend/lib/core/perf/field_summary.dart`): at each game's end, and of the play
  before a tab was hidden. As `navigator.sendBeacon` sends it: `text/plain`, JSON inside, no
  account. `summary.clean` keeps only its known shape and labels from the closed lists of
  `vocabulary.py` (screens, controls, socket events, routes with ids as `·`). Of the phone it
  keeps the kind ("android chrome", in `device`), coarse numbers, the `renderer` ("skwasm" or
  "canvaskit"), `isolated` (a boolean) and `fallback` (only `wasm_start_failed`). 8 KB at most
  (413), not a summary or too deep is 400, limited per address (`field_summary`, 600 an hour).
  Rows are stamped to the hour; one statement clears rows older than 30 days and all but the
  newest 2,000. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30; 60 at most) merged, for the owner only: 404 unless
  the `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, the report is closed
  to everyone). It says how many summaries ended a game, and per kind of tap and device
  each leg's median, 90th percentile and worst, and `idle`; per
  phone the screens with most long frames and the screen changes timed from their cause
  (`uncaused` counts the rest); requests, with `setup`, `before` and `wait` where
  `Timing-Allow-Origin` lets the browser tell; cold starts; and `server`: what the server
  counted of itself over 30 days: the totals. `by` splits them per (commit,
  renderer, device, `isolated`, `fallback`; none is "unknown"), newest first, `groups=N` of them
  (6; at most 12), `groups_left_out` the rest. `commit` and `renderer` pick the summaries before
  `last`; a bad value is 400. Allowance: `field_report`, 60 an hour.
  `FIELD_REPORT_KEY=... just field-report [--commit P] [--renderer R] [--groups N]`
  prints it (`tool/field_report.py`).
- `FieldSummary` (migration 0001): `received_at`, `commit`, `device`, `body`.
- `ServerCount` (migration 0002): `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`.
  `counts.add(word)` is one statement (this hour's row made or raised; that word's rows older
  than 30 days go with it). A game app calls it where something goes wrong the owner
  should see but the logs keep only an hour: `repair_failed` (`backend/apps/onuw/repair.py`).
  No game, player or table.

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`) and
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`,
`backend/tests/core/test_open_routes.py`.
