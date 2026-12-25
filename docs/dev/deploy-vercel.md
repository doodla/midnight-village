# Running the server and the app on Vercel

Two Vercel projects: the server (`backend/`, project `midnight-village`) and the web app
(`frontend/`, project `midnight-village-app`). Local development, the tests and the harness
use the `memory` timer backend (`ONUW_TIMER_BACKEND = "memory"`, the default) and need no
Vercel account.

## Which pushes deploy (and the daily cap)

Neither project builds `main`. Each builds one branch of its own: the server `live-server`,
the app `live-app` (`"git": {"deploymentEnabled": ...}` in `backend/vercel.json` and
`frontend/vercel.json`; each project's Production Branch Tracking is set to the same branch).

After every merge to `main`, "Deployed Check" runs `tool/promote_live.py`: it moves a live branch to the merged
commit only when the files that side ships changed (everything under `backend/` or `frontend/` except tests and
Markdown), only once every check `docs/dev/main-ruleset.json` requires has passed on that commit's exact tree, the
server before the app, forward only and never below the rollback floor (`FLOOR` in the script). Each refusal is a red
run saying why. If the gate itself is broken, "Run workflow" on `main` with `skip_waits` skips the two waits.

### Without waiting twice, and groups

Main repeats every check on a merged commit, which takes longer than the merge itself. The release does not wait
for that when `tool/live_proof.py` proves that every required check already succeeded, at the first attempt, on
exactly the merged tree (its docstring lists what a proof needs). **Any doubt waits for main's own checks**; so do,
always, a migration and a change to what checks, builds or releases the game (`tool/protected.py`). A tool that no
required check or release runs, a backend test set-up (conftest) and the app's `pubspec` files count like any other
file; the description says why the last two change (`tool/guard_edits.py`).

* **Main skips its own checks for a merge that takes this short way** (`tool/main_round.py`); the run says "Proved
  by" with the links. Anything that waits runs them in full, to the end unless a newer merge replaces them. So does
  the first merge a day or 25 changes after the last full round, and every merge while the issue "main is red" is
  open. A test that fails only sometimes can show after the change is live: that issue then says that these files
  had passed before.
* **After a failed live check** only a way back takes the short way, and mostly it too waits for main's checks:
  it needs a tree whose own live check passed.
* **`just release` is the one way to merge**, for one change too: `just release --merge 477`; for up to four checked
  once together, `just release 477 474`, then `just release --merge 477 474`. When it refuses, and who steps out of
  a red group: the docstring of `tool/release.py`. Tools and players' changes never share a group. A migration goes
  alone, and so does what the required checks or the release really run (`ALONE` in `tool/protected.py`).
* **Turns:** a merge replaces main's running checks, so a steady stream of merges would leave main never checked and
  nothing would go live. `just release --merge` refuses until it is your turn. GitHub's auto-merge, `gh pr merge` and
  a merge by `gh api` keep no turns: the Bash guard refuses them and names the command to use.
* **Joined branches left over after a merge** do nothing. Only a person can delete them, on GitHub's branches page.
* **Should the proof itself ever be in doubt**: `tool/promote_live.py --no-short-way`.

### The rest

* **Daily cap**: 100 deployments created per day on Hobby, preview or production, per project;
  builds cancelled by an Ignored Build Step still count, which is why this uses
  `git.deploymentEnabled`, not `ignoreCommand`.
* **Nobody pushes to `live-server` or `live-app` by hand**: the Bash guard refuses it
  (`.claude/hooks/push_rules.py`) and GitHub's rulesets (`docs/dev/rulesets/`) let only the
  release job's key move them.
* **A one-off preview**: `vercel deploy` from a linked checkout. It counts toward the cap, and the
  server needs the new address in `ALLOWED_HOSTS`.

## Resources

1. **Postgres** (any provider; the **pooled** connection string).
2. **Redis** for the Channels layer (`channels_redis`).
3. **Vercel Queues** (the topic `onuw-timers` is created by publishing).

## Environment variables (server)

| Variable | Notes |
|---|---|
| `DJANGO_SETTINGS_MODULE` | `config.settings.vercel` |
| `SECRET_KEY` | required |
| `DATABASE_URL` | required, pooled `postgres://...` |
| `REDIS_URL` | required (`rediss://...`) |
| `ALLOWED_HOSTS` | comma-separated. Every address people use must be listed (but `VERCEL_URL` and `VERCEL_PROJECT_PRODUCTION_URL`, added by the settings), or Django answers 400. Set today: `midnight-village-anthelion.vercel.app`, `midnight-village-api.vercel.app`, `midnight-village-git-main-anthelion.vercel.app` and the app's host `midnight-village-app-anthelion.vercel.app` (the socket origin check uses this list). Applies from the next build. |
| `CORS_ALLOWED_ORIGINS` | comma-separated origins of the app |
| `CSRF_TRUSTED_ORIGINS` | comma-separated (admin only) |
| `DB_CONN_MAX_AGE` | optional, default `0` |
| `DB_SSLMODE` | optional, default `require` |
| `ONUW_TIMER_QUEUE_TOPIC` | optional, default `onuw-timers` |
| `CRON_SECRET` | the timer sweep's secret (`Authorization: Bearer ...`); unset = the sweep refuses everything |
| `FIELD_REPORT_KEY` | optional: the owner's key to the phones' speed report, the same on the owner's machine for `just field-report`; unset = the report answers 404 to everyone (the summaries are still kept) |

No server secret lives in the repo. `DEBUG` is off (`backend/config/settings/vercel.py`), so the
harness endpoints answer 403.

## What the platform requires of the code

* Instances are short-lived and several run at once, so nothing is kept in a process: a timer is a row fired by a
  queue message (`backend/apps/core/timers.py`), presence is socket rows with heartbeats
  (`backend/apps/core/presence.py`), and the lazy repair (`backend/apps/onuw/repair.py`) re-publishes what was lost.
  Under `memory` exactly one process is assumed.
* Socket sends go before the answer: an instance may be frozen once it has answered.
* The timer sweep `/api/onuw/internal/sweep-timers/` is a backstop only: no `crons` entry is in the repo and Hobby
  crons run daily at most.
* Queue messages arrive up to about 1 s late, the same for every player; deadlines close that much after the stored
  `phase_deadline`.
* `vercel-queue` is a normal dependency: the build installs no extras. The build runs `migrate`
  (`[tool.vercel.scripts]` in `backend/pyproject.toml`).
* `daphne` stays out of the live `INSTALLED_APPS`: it imports Twisted on every cold start.

Not yet seen on the live server: a socket closed at the function's maximum duration mid-game,
a silent death noticed by the presence check, the longest queue delay (the 3600 s phase limit),
a cold start after a long idle, many tables at once.

## Request limits

Only four kinds of request are limited, all open to anyone without signing in: making a guest, the players-online
number, the phones' speed summaries and the owner's report of them (the numbers: `DEFAULT_THROTTLE_RATES` in
`backend/config/settings/base.py`). Nothing a table does in a game is limited. They are there to stop one runaway
script filling the database with guests, not to police players: friends at a table share one address, so an allowance
is several tables all retrying at once. The count is per address (the one Vercel writes itself,
`x-vercel-forwarded-for`) and per server instance. Why that is enough: `backend/apps/core/throttles.py`.

## The app (web and Android)

* **Web**: root `frontend`, build `bash tool/vercel_build.sh`, output `frontend/build/web`. One build holds both the
  WebAssembly app, drawing on its own thread (Chrome and Edge, cross-origin isolated by the headers in
  `frontend/vercel.json`), and the JavaScript one (Safari, Firefox, a browser with no WasmGC). A WebAssembly build
  that fails to start gives way to the JavaScript one at once, until the next deploy
  (`frontend/web/flutter_bootstrap.js`). A start that hangs without failing is not caught (that needs a timer). A
  failed build fails the deploy. Known risk below Flutter 3.50: flutter/flutter#190039.
  `just web-smoke` runs the Vercel build and opens it in Chromium, those phones too; the check
  after each merge (below) reads the live page's `_flutter.buildConfig` and fetches every file
  of both builds it names. `frontend/vercel.json` sends every path that is not under `/assets/` and has no extension to
  `index.html` (so `<origin>/join/<code>` opens the app) and answers a missing file with a real
  404. `API_ORIGIN` is a project variable (`https://midnight-village-anthelion.vercel.app`).
  Production address `https://midnight-village-app-anthelion.vercel.app`, branch `live-app`.
* **The server must know the app's address**: its host in `ALLOWED_HOSTS` and its origin in
  `CORS_ALLOWED_ORIGINS`, then a server redeploy.
* **The toolbar**: a build with no `ENV` is prod and has no `/debug` toolbar; dev is explicit
  (`--dart-define=ENV=dev`). A deploy with the toolbar in it fails (`frontend/tool/check_release_has_no_debug.sh`).
* **Removing or renaming a file the app draws, and a new build reaching an open tab** (owner: reload only when nobody
  waits): `frontend/docs/app-rules.md`, "An app left open". The installed Android app never reloads; it only talks to
  a newer server, which is one more reason every server change is deploy-safe.
* **Upgrading Flutter**: from 3.41 Flutter's service worker removes itself (flutter/flutter#156910), so the worker is
  ours, in `frontend/web_worker/` (its head comment says what differs from Flutter's). An engine change can start one
  open with the new bootstrap and the old cached `main.dart.js`: check it with `just web-smoke` and a slow
  `main.dart.js` before shipping.
* **Android**: `API_ORIGIN=<server> PUBLIC_ORIGIN=<web app> just build-android` (what it needs and refuses:
  `frontend/tool/build_android.sh`). Hand out `app-arm64-v8a-release.apk`.
* **The signing key is public, on purpose** (owner, 22 November 2026: keep it in the repo; the app is not
  sent to the play store yet, custom installs only, and it is rotated when publishing): `frontend/android/release-key/`. Replace it with a private key kept as a build
  secret before any store release. An APK signed with another key does not update in place: uninstall once.
* **Table links open the installed app**: the manifest's `https://<PUBLIC_ORIGIN host>/join/`
  filter and `frontend/web/.well-known/assetlinks.json` (a test fails if it and the key
  disagree). A new web origin needs an APK built with it.
* **The scanner** decodes natively where the browser can, else with zxing-wasm from the app's own files
  (`frontend/web/zxing`), never from a CDN.
* **Deployment Protection is off on both projects** so phones need no Vercel login.

## Android app download

`.github/workflows/android-download.yml` builds the arm64 APK on every push to `main` that touches `frontend/**` (and
by hand) and replaces `midnight-village.apk` on the rolling release `android-latest`. `<app origin>/app` redirects
there (`frontend/vercel.json`); 01 shows "Get the app" in an Android browser only. It is not a required check; a failed
build leaves the previous file.

## The check after each merge

"Deployed Check" (`.github/workflows/deployed-check.yml`, `tool/deployed_check.py`; its
docstring lists the steps) moves the live branches. **Once ten changes went in since the last try, it also
tries the live game** (`tool/live_due.py`; nobody plays yet, so not after every release): it waits for both
builds to serve the merged commit, then plays a real Start, Join, deal and restart against the live addresses with no
account, and every guest leaves at the end. Not due, its job "Live game works after the merge" shows as
skipped and the run says "NOT DUE": nothing reads that as passed. After a failure every release is tried until one
passes. To look at it now: "Run workflow" on `main` (its pass is not counted, its failure is). **After every release** `tool/live_builds.py` reads on GitHub
whether Vercel built what each live branch holds, and a failed build is a red run; when Vercel did not say, the live game is tried, due or not.
**How long it took** (`--timings`, `tool/deployed_timing.py`): every request of this step is timed over a connection kept open,
and each read is repeated five times and the settings change three.
The run's summary on GitHub shows a table per kind of request: the caller's time (first, median, worst)
and the server's own `Server-Timing` header (`total`, and `connect` when it made a database connection),
then how long after the deal and play again were sent the other guests' sockets had the event.
The same numbers are kept 30 days as the run's `deployed-timings` file, to compare two merges:
`uv run tool/deployed_timing.py compare <before.json> <after.json>` sets two runs side by side.
A report only: no number fails the check (the runner's network is noisy; a budget waits for a week of numbers).
The database and Redis are asked twice, seconds apart, before that step is red (`tool/deployed_deep.py`); red, it
says why the database failed: `slow` (no connection in time), `slow_query` (connected, no answer in time), `refused` or `error`.
It leaves five guest accounts per run (`Deploy check A`, `B`, `C`, ...; no table, no game).
The run also says which changes the release carried, which went in since the last try that passed (the
suspects when it fails), and the one command that undoes the release.
When it fails the run is red on `main` with one `ok` or `FAIL` line per step: players may be
looking at a broken game, so go back (below). By hand:
`uv run tool/deployed_check.py --api <server origin> --app <app origin>`.
`backend/tests/core/test_deployed_check.py` and `test_deployed_sockets.py` run it against a
local server on every pull request.

### Going back

**The way back is forward:** `just revert-release <PR number or commit> [<another> ...]`
(`tool/revert_release.py`) makes one branch from `main` that undoes them (a group: all its numbers) and says which side
redeploys and what its migrations need; it pushes only with `--push`. Nobody moves a live branch
back (GitHub and the Bash guard refuse it).

- **Migrations stay.** Undoing their schema is a new, deploy-safe migration.
- **Faster, by the owner only: Vercel's Instant Rollback** (to the immediately previous
  production deployment only). Afterwards later merges build but do not go live until someone
  promotes a deployment in Vercel; the release job refuses to move the app meanwhile. Never
  promote a deployment older than `FLOOR` in `tool/promote_live.py`.
- **Data**: Neon's Free plan restores up to 6 hours back and keeps one manual snapshot: take it
  before merging a migration that moves data.

## The watch between merges

"Live Watch" (`.github/workflows/live-watch.yml`) runs the check after each merge, moving nothing, only when started
by hand: on a clock it would wake a server and a database that sleep when nobody plays. It fails twice, 2 minutes
apart: it opens an issue, "the live game may be down" (who is put on it, and when: `tool/live_watch.py`). Cost: five
guest rows and Neon awake about 7 minutes a run. It does not prove the phone's side of an event, the game socket,
queue timers or a night action.

## Seeing the live app (observability)

Nobody copies a report by hand: the live app measures itself, and the numbers land where the owner can look
(both projects are on Hobby).

- **Speed Insights (Vercel, free on Hobby)**: the browser's own Core Web Vitals from real phones, INP among them. Where:
  the app project's **Speed Insights** tab, the Real Experience Score by route (the separate INP, LCP and CLS numbers
  are the paid Plus).
- **Web Analytics (Vercel, free on Hobby, 50,000 events a month)**: page views by route, device and country. It counts
  nothing until the owner presses **Enable** on the app project's Analytics tab (no tool or project setting does it).
- **What either is told of the address**: the route pattern (`/join/[code]`), never what fills it, nor the query; no
  request's `Referer` names the address either. How: `frontend/lib/core/perf/vercel_insights_web.dart`; `just web-smoke`
  checks what the two scripts really send for a table's link. Vercel's host itself still serves, and logs,
  `/join/<code>` when a phone opens a link, like any page. There is no CSP.
- **The phones' own numbers (our server)**: the app sends a small summary at each game's end and of the play before the
  tab is hidden (`frontend/lib/core/perf/field_summary.dart`, `field_beacon.dart`). A build with no commit sends nothing.
  Measuring can never change what the app does: every hook goes through a guard that drops whatever the recorder
  throws (`GuardedRecorder`), and `--dart-define=FIELD_QUIET=true` runs the tests and the harness with it on.
- **What the server keeps**, its limits, and the report's options: `backend/apps/observe/README.md`. Every label is a
  word of the closed lists (`vocabulary.py`), so no name, role, code or id can be kept.
- **Reading them is the owner's only**: a summary sent mid-game says which screens and controls one phone used, which
  can tell what it did at night, so the report answers 404 unless the request carries the server's `FIELD_REPORT_KEY`.
  With the key on both sides, `FIELD_REPORT_KEY=... just field-report` prints the last summaries merged.
  `backend/tests/core/test_open_routes.py` checks every route: no 5xx for a hostile body or address, and nothing a
  caller sends comes back to anyone without an account.
- **Not free, so not on** (each needs Pro): Speed Insights Plus, Observability Plus, drains, Web Analytics custom
  events. On Hobby, Observability keeps 12 hours with no latency figures and runtime logs keep 1 hour.

## Deploy-safe changes

The previous build serves while `migrate` runs on the one live database, on every deploy of the server.

- **Migrations are frozen once pushed.** To change the schema again, add a NEW migration; never edit a pushed one.
  (A model change without its migration fails `just check`.)
- **No application code in a migration** (no `from apps...`): copy what it needs, frozen (`backend/tests/test_migration_rules.py`).
- **`SET LOCAL lock_timeout = '5s'` is the first operation** of every migration (same test): an ALTER that cannot get
  its lock fails the build instead of blocking the live site behind it.
- **Every new NOT NULL column has a `db_default`** (and a Python `default`): the old code's INSERTs omit it.
  A backfill touches only what it must (finished tables stay blank), and new code treats a blank value as "not backfilled yet".
- **A column is removed in two pushes**, because every INSERT of the previous code's model names it.
  Push 1: take the field out of the model with `SeparateDatabaseAndState` (state only) and give the column a database default
  (the pattern, with its test: `backend/apps/core/migrations/0011_lobbymember_is_ready_left_to_the_database.py`).
  Push 2, once push 1 is live: drop the column, database only
  (`backend/apps/core/migrations/0012_lobbymember_drop_is_ready.py`, with a frozen INSERT in push 1's shape).
  After push 2 a build from before push 1 can neither read nor write that table: raise the rollback floor, `FLOOR` in
  `tool/promote_live.py`, below which the release job puts nothing on a live branch.
- **The previous build is run against the new schema** on every pull request with a migration: `just previous-build-check`
  runs the tests of the build that really serves (`live-server`, which can be several merges behind main) on a database
  with every migration that waits to go live. It covers one step back, which is what a deploy does; a rollback further
  back is a decision, not a check.
- **A migration goes alone:** never in a group, never without main's own checks (the tools refuse).
- **A migration that moves or fills data gains a case in `backend/tests/test_migrations.py`** (`just test-migrations`; its
  docstring says how). Never add columns to the old code's INSERTs (`backend/tests/old_code.py`).
- **A new socket event type reaches instances that have no handler:** consumers extend `core.consumers.TolerantJsonWebsocketConsumer`,
  which drops an unknown type with a warning (and raises in tests, so a misspelled type still fails).
- **Rolling back past practice players** (code without `backend/apps/core/practice.py`): first close every table with a
  `LobbyMember` whose username starts with `practice-`, or the old code could hand a table to one.
