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
  and `landed` later, maybe in the next summary), `errors` (per screen, how often the app itself broke, by
  where and class, never its text; a summary of these alone is kept), `stalls` (tasks and frames of 1 s or more, the worst) and `restart` (the last game's page
  `died`, `reloaded` or `discarded`). 8 KB at most
  (413), not a summary or too deep is 400, limited per address (`field_summary`, 600 an hour).
  Rows are stamped to the hour; one statement clears rows older than 30 days and all but the
  newest 2,000. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30; 60 at most) merged, for the owner only: 404 unless
  the `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, closed to all).
  It says how many summaries ended a game; per kind of tap and device each leg's median,
  90th percentile and worst, and `idle`; per phone the screens with most long frames and
  the screen changes timed from their cause (`uncaused` counts the rest); requests, with
  `setup`, `before` and `wait` where `Timing-Allow-Origin` allows; cold starts; `failed`, `lost_taps`, `errors`,
  `stalls` and `restarts`; and `server`: the server's own counts over 30 days. `by` splits them per (commit,
  renderer, device, `isolated`, `fallback`; none is "unknown"), newest first, `groups=N` of them
  (6; at most 12), `groups_left_out` the rest. `commit` and `renderer` pick the summaries before
  `last`; a bad value is 400. Allowance: `field_report`, 60 an hour.
  `FIELD_REPORT_KEY=... just field-report [--commit P] [--renderer R] [--groups N]`
  prints it (`tool/field_report.py`).
- The evening's diary (`diary.py`): the events a whole table hears, as plain lines in Redis, 30 days
  from an evening's first line, then gone. People are letters, new ones each evening; an ALLOWED
  list (`_says`) names every event and field that may be in it: never a name, a code, an id, a card
  somebody had, a night action, who voted or for whom, or who won. It goes in a round trip the
  socket messages make anyway (`rider` of `backend/apps/core/channel_layer.py`), so a move pays no trip, and a failed
  one is dropped. SWITCHED OFF until the game's owner says so (`diary.ON`). `GET /api/observe/diary/?last=N` (1; at most 20) gives the newest, behind the
  report's key and allowance; `just field-report --evenings N` prints them (`tool/field_evenings.py`).
- `FieldSummary` (migration 0001): `received_at`, `commit`, `device`, `body` (JSON: a new key needs no migration).
- `ServerCount` (migration 0002): `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`.
  `counts.add(word)` is one statement (this hour's row made or raised; its word's rows past
  30 days go). A game app calls it for what the owner must see beyond the logs' one hour:
  `repair_failed` (`backend/apps/onuw/repair.py`).
  No game, player or table.

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`) and
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`,
`backend/tests/core/test_open_routes.py`.
