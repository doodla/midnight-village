# apps.observe: what the live app measures of itself

The phones' own speed, kept for the owner (`docs/dev/deploy-vercel.md`, "Seeing the live app").
No game logic; imports `apps.core.throttles` and `apps.core.wire` only.

- `POST /api/observe/summary/` (`views.SummaryView`): one summary from the app's field recorder
  (`frontend/lib/core/perf/field_summary.dart`), at each game's end or as a tab is hidden:
  `text/plain` with JSON inside, no account. `summary.clean` keeps only its known shape and the
  closed lists of `vocabulary.py`. Of the phone: its kind (`device`, "android chrome"), coarse
  numbers, `renderer`, `isolated`, `fallback`. Of the play: `failed` (per request: no answer, server
  error), `lost_taps` (per kind of tap: `lost`, and `landed` later), `missed_holds` (cards held that
  never showed: one number), `stalls` (tasks and frames of 1 s or more, the worst), `restart` (the
  last game's page `died`, `reloaded` or `discarded`). A press of half a second or more is its own
  kind of tap ("nightBoard hold card"): so how often a card was held on an unnamed phone is there,
  with no player, game, table or role. Over 8 KB is 413, not a summary or too deep 400; per address
  600 an hour (`field_summary`). Rows are stamped to the hour; those past 30 days or the newest
  2,000 are cleared. Answers 204.
- `GET /api/observe/report/?last=N[&commit=<hex>][&renderer=<name>][&groups=N]` (`report.build`):
  the last N summaries (30; at most 60) merged, for the owner only: 404 unless the
  `X-Field-Report-Key` header is the `FIELD_REPORT_KEY` setting (unset, closed to all). Summaries
  that ended a game; per kind of tap and device each leg's median, 90th percentile and worst, and
  `idle`; per phone the screens with most long frames and the screen changes timed from their cause
  (`uncaused`: the rest); requests, with `setup`, `before` and `wait` where `Timing-Allow-Origin`
  allows; cold starts; `failed`, `lost_taps`, `missed_holds`, `stalls`, `restarts`; `server`: the
  server's own counts, `last_day` and `last_30_days`. `by`: the same per (commit, renderer, device,
  `isolated`, `fallback`), newest first, `groups=N` of them (6; at most 12), `groups_left_out` the
  rest. `commit` and `renderer` pick before `last`; a bad value is 400. 60 an hour (`field_report`).
  `just field-report [args]` prints it, with `FIELD_REPORT_KEY` set (`tool/field_report.py`).
- `FieldSummary`: `received_at`, `commit`, `device`, `body` (JSON).
- `ServerCount`: `word` (one of `vocabulary.SERVER_COUNTS`), `hour`, `n`; no game, player or table.
  `counts.add(word)` is one statement, which also clears its word past 30 days: what the owner must
  see beyond the logs' one hour. A game app calls it (`repair_failed`,
  `backend/apps/onuw/repair.py`); `apps.core.failures` tells `counts.on_failure` of `request_failed`
  (a 500, which waits at most 0.3 s for it; not an unknown address), `timer_failed` (each failed
  delivery) and `socket_failed`. A database down or full counts none.
- `last_day.last_day()`: the last day in words only (`game_ended`, `storage`; `none`, `some` or
  `many` failures and lost taps), for everyone, in the deep health answer
  (`backend/apps/core/health.py`).

Samples: `contract_samples/http/observe/` (`backend/tests/contract/observe_scenarios.py`),
`contract_samples/app/field_summary.json`. Tests: `backend/tests/observe`, `backend/tests/core/test_open_routes.py`.
