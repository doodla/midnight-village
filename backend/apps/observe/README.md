# apps.observe: what the live app measures of itself

The phones' own speed, kept for the owner (`docs/dev/deploy-vercel.md`, "Seeing the live app").
No game logic; imports `apps.core.throttles` and `apps.core.wire` only.

- `POST /api/observe/summary/` (`views.SummaryView`): one summary from the app's field
  recorder (`frontend/lib/core/perf/field_summary.dart`): at each game's end, and of the play
  before a tab was hidden. As `navigator.sendBeacon` sends it: `text/plain`, JSON inside, no
  account. `summary.clean` keeps only its known shape and labels from the closed lists of
  `vocabulary.py` (screens, controls, socket events, routes with ids as `·`). Of the phone it
  keeps the kind ("android chrome", in `device`), coarse numbers, the `renderer` ("skwasm" or
  "canvaskit"), `isolated` (a boolean) and `fallback` (only `wasm_start_failed`); of the play,
  `failed` (per request, no answer or a server error), `lost_taps` (per kind of tap, `lost`
  and `landed` later, maybe in the next summary), `missed_holds` (cards held that never showed: one number),
  `stalls` (tasks and frames of 1 s or more, the worst) and `restart` (the last game's page
  `died`, `reloaded` or `discarded`). Taps are counted per kind, a press of half a second or more
  as its own ("nightBoard hold card"): so how often a card was held on an unnamed phone is in the
  summary, with no player, game, table or role. 8 KB at most
  (413), not a summary or too deep is 400, limited per address (`field_summary`, 600 an hour).
  Rows are stamped to the hour; one statement clears rows older than 30 days and all but the
  newest 2,000. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30; 60 at most) merged, for the owner only: 404 unless
  the `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, closed to all).
  It says how many summaries ended a game; per kind of tap and device each leg's median,
  90th percentile and worst, and `idle`; per phone the screens with most long frames and
  the screen changes timed from their cause (`uncaused` counts the rest); requests, with
  `setup`, `before` and `wait` where `Timing-Allow-Origin` allows; cold starts; `failed`, `lost_taps`, `missed_holds`,
  `stalls` and `restarts`; and `server`: the server's own counts, `last_day` and `last_30_days`. `by` splits them per (commit,
  renderer, device, `isolated`, `fallback`; none is "unknown"), newest first, `groups=N` of them
  (6; at most 12), `groups_left_out` the rest. `commit` and `renderer` pick the summaries before
  `last`; a bad value is 400. Allowance: `field_report`, 60 an hour.
  `FIELD_REPORT_KEY=... just field-report [--commit P] [--renderer R] [--groups N]`
  prints it (`tool/field_report.py`).
- `FieldSummary` (migration 0001): `received_at`, `commit`, `device`, `body` (JSON: a new key needs no migration).
- `ServerCount` (migration 0002): `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`.
  `counts.add(word)` is one statement (this hour's row made or raised; its word's rows past
  30 days go). A game app calls it for what the owner must see beyond the logs' one hour:
  `repair_failed` (`backend/apps/onuw/repair.py`). By themselves, one statement as the
  failure is handled (`counts.on_failure`): `request_failed` (an answer 500; an
  address that is not ours is a 404), `timer_failed` (each failed delivery) and `socket_failed`, told by
  `apps.core.failures`. Not counted: a database that is down or full.
  A 500 waits at most 0.3 s for its count.
  No game, player or table.
- `last_day.last_day()`: the last day in words only (`game_ended`, `storage`, and `none`, `some` or `many`
  failures and lost taps), shown to everyone in the deep health answer (`backend/apps/core/health.py`).

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`) and
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`,
`backend/tests/core/test_open_routes.py`.
