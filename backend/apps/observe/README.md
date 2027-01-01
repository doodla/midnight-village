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
  lost taps, disconnects, error counts, stalls, restarts and `pace` (how steadily pictures came while
  something moved, per screen and per named change of screen) can be measured without storing names,
  roles, targets, raw browser strings or exception text. Reports keep at most 16 samples per timing.
  Rows are stamped to the hour and pruned after 30 days or beyond the latest 2,000.
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]`
  (`report.build`): the last N summaries (30; 60 at most) merged, for the owner only: 404 unless
  the `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, closed to all).
  It says how many summaries ended a game; per kind of tap and device each leg's median,
  90th percentile and worst, and `idle`; per phone the screens with most long frames and
  the screen changes timed from their cause (`uncaused` counts the rest); requests, with
  `setup`, `before` and `wait` where `Timing-Allow-Origin` allows; cold starts; `failed`, `lost_taps`, `errors`,
  `stalls` and `restarts`; `pace` (below); and `server`: the server's own counts over 30 days. `by` splits them per (commit,
  renderer, device, `isolated`, `fallback`; none is "unknown"), newest first, `groups=N` of them
  (6; at most 12), `groups_left_out` the rest. `commit` and `renderer` pick the summaries before
  `last`; a bad value is 400. Allowance: `field_report`, 60 an hour.
  `FIELD_REPORT_KEY=... just field-report [--commit P] [--renderer R] [--groups N]`
  prints it (`tool/field_report.py`).
- `pace` is measured only while something moves (`frontend/lib/core/perf/field_pacing.dart`). THE figure is
  `smooth`, 1 - `missed` / `due`: of the 1/60 s slots that passed, the share a picture came in. A steady
  45 a second is about 75 % smooth and never `late`; `late`, `over_50`, `over_100` and `worst` are for hitches.
  Read `pictures` / `due` beside it: low smooth with pictures near due means uneven drawing times, not
  missing pictures (drawings of 4 and 13 ms in turn can read 50 %).
  Of the late ones, `page` is the page's own frame, `drawing` from sent to back, so also a page too busy
  to take the picture back.
  A 90 or 120 Hz phone is held to 60 too: 100 % says it kept 60, not its own rate. Two pictures in one
  slot fill one, so its `due` is below `pictures`, and `per_second` may be over 60.
  A picture is filed under the screen shown when its frame began, so the one a change opens with can
  count under the screen being left; `changes` files it under its change. The first picture a page
  shows has none before it and is not counted. An entry without `due` and `missed` (the first builds)
  is kept, and adds nothing to `smooth`.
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
