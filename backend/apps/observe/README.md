# apps.observe: what the live app measures of itself

The phones' own speed, kept for the owner (`docs/dev/deploy-vercel.md`, "Seeing the live app").
No game logic; imports `apps.core.throttles` and `apps.core.wire` only.

- `POST /api/observe/summary/` takes anonymous JSON as `text/plain`. The limit is 600 requests per address
  per hour. Invalid data gets 400 and bodies above 8 KB get 413. A 204 confirms a saved summary or retry.
- The web recorder captures at rest after results or disconnect, and immediately on hide.
  `FieldQueue` saves up to 16 reports per API in local storage before keepalive fetch.
  `FieldDelivery` retries with backoff, on reconnect, resume and next visit. It drops 400 and 413
  and expires reports after 24 hours on access. Blocked storage limits retries to the open tab.
  Killing the process may skip the last capture.
- Each report has its own optional `delivery_id` of 32 random lowercase hex digits. Without one, every
  POST counts. `storage.save_summary` commits the receipt and report together. Only the ID digest and
  hour enter the separate receipt table. Keyed requests prune receipts after 48 hours.
- `summary.clean` accepts only known fields and labels in `vocabulary.py`. Requests have route templates.
  Device classes, renderer, isolation and fallback, tap and frame timings, failures, votes, late replies,
  lost taps, disconnects, error counts, stalls, restarts and `pace` can be measured without storing names,
  roles, targets, raw browser strings or exception text. Reports keep at most 16 samples per timing.
  Rows are stamped to the hour and pruned after 30 days or beyond the latest 2,000, by a timer of their own when nobody plays
  (`storage.clear_old`).
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30; 60 at most) merged, for the owner only: 404 unless
  the `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, closed to all).
  It says how many summaries ended a game; per kind of tap and device each leg's median,
  90th percentile and worst, and `idle`; per phone the screens with most long frames and
  the screen changes timed from their cause (`uncaused` counts the rest); requests, with
  `setup`, `before` and `wait` where `Timing-Allow-Origin` allows; cold starts; `failed`, `lost_taps`, `errors`,
  `stalls` and `restarts`; `pace` (below); `server`: the server's own counts, `last_day` and `last_30_days`;
  `would_have_rung`: on how many days an alarm raised by play would have rung (`rehearsal.py`; nothing
  rings). `by` splits them per (commit,
  renderer, device, `isolated`, `fallback`; none is "unknown"), newest first, `groups=N` of them
  (6; at most 12), `groups_left_out` the rest. `commit` and `renderer` pick the summaries before
  `last`; a bad value is 400. Allowance: `field_report`, 60 an hour.
  `FIELD_REPORT_KEY=... just field-report [--commit P] [--renderer R] [--groups N]`
  prints it (`tool/field_report.py`).
- `pace` (rules: `frontend/lib/core/perf/field_pacing.dart`) counts only while something moves. Its figure is `smooth`,
  1 - `missed` / `due`: the share of 1/60 s slots a picture came in, on faster screens too; the rest is for hitches.
  Low `smooth` with `pictures` near `due` means uneven drawing times, not missing pictures.
- The evening's diary (`diary.py`): the events a whole table hears, as plain lines in Redis, 30 days
  from an evening's first line, then gone. People are letters, new ones each evening; an ALLOWED
  list (`_says`) names every event and field that may be in it: never a name, a code, an id, a card
  somebody had, a night action, who voted or for whom, or who won. It goes in a round trip the
  socket messages make anyway (`rider` of `backend/apps/core/channel_layer.py`), so a move pays no trip, and a failed
  one is dropped. SWITCHED OFF until the game's owner says so (`diary.ON`). `GET /api/observe/diary/?last=N` (1; at most 20) gives the newest, behind the
  report's key and allowance; `just field-report --evenings N` prints them (`tool/field_evenings.py`).
- `FieldSummary`: `received_at`, `commit`, `device`, `body` (JSON).
- `ServerCount`: `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`; no game, player or table.
  `counts.add(word)` is one statement, which also clears its word past 30 days: what the owner must
  see beyond the logs' one hour. A game app calls it (`repair_failed`,
  `backend/apps/onuw/repair.py`); `apps.core.failures` tells `counts.on_failure` of `request_failed`
  (a 500, which waits at most 0.3 s for it; not an unknown address), `timer_failed` (each failed
  delivery) and `socket_failed` (also a game socket closed with 4011). From a socket at most four are told at
  once, the rest lost. A database down or full counts none.

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`),
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`, `backend/tests/core/test_open_routes.py`.
