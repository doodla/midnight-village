# apps.observe: what the live app measures of itself

The phones' own speed, kept for the owner (`docs/dev/deploy-vercel.md`, "Seeing the live app").
No game logic; imports `apps.core.throttles` and `apps.core.wire` only.

- `POST /api/observe/summary/` (`views.SummaryView`): one summary from the app's field recorder
  (`frontend/lib/core/perf/field_summary.dart`), at each game's end or as a tab is hidden:
  `text/plain` with JSON inside, no account. `summary.clean` keeps only its known shape and the
  closed lists of `vocabulary.py`. Of the phone: its kind (`device`, "android chrome"), coarse
  numbers, `renderer`, `isolated`, `fallback`. Of the play: `failed` (per request: no answer, server
  error), `lost_taps` (per kind of tap: `lost`, and `landed` later), `stalls` (tasks and frames of 1
  s or more, the worst), `errors` (per screen, how often the app itself broke, by where and class,
  never its text; a summary of these alone is kept), `restart` (the last game's page `died`, `reloaded` or `discarded`). Over 8
  KB is 413, not a summary or too deep 400; per address 600 an hour (`field_summary`). Rows are
  stamped to the hour; those past 30 days or the newest 2,000 are cleared. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]` (`report.build`):
  the last N summaries (30; at most 60) merged, for the owner only: 404 unless the
  `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, closed to all). Summaries
  that ended a game; per kind of tap and device each leg's median, 90th percentile and worst, and
  `idle`; per phone the screens with most long frames and the screen changes timed from their cause
  (`uncaused`: the rest); requests, with `setup`, `before` and `wait` where `Timing-Allow-Origin`
  allows; cold starts; `failed`, `lost_taps`, `errors`, `stalls`, `restarts`; `server`: the server's own
  counts, `last_day` and `last_30_days`; `would_have_rung`: on how many days an alarm raised by
  play would have rung (`rehearsal.py`; nothing rings). A tap that ended its stage can read as
  lost though it landed. `by`: the same per (commit, renderer, device, `isolated`, `fallback`),
  newest first, `groups=N` of them (6; at most 12), `groups_left_out` the rest. `commit` and
  `renderer` pick before `last`; a bad value is 400. 60 an hour (`field_report`). `just
  field-report [args]` prints it, with `FIELD_REPORT_KEY` set (`tool/field_report.py`).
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
  delivery) and `socket_failed`. A database down or full counts none.

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`),
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`, `backend/tests/core/test_open_routes.py`.
