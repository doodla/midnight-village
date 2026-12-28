# Running the server and the app on Vercel

Two Vercel projects: the server (`backend/`, project `midnight-village`) and the web app
(`frontend/`, project `midnight-village-app`). Local development, the tests and the harness
use the `memory` timer backend (`ONUW_TIMER_BACKEND = "memory"`, the default) and need no
Vercel account.

## Which pushes deploy (and the daily cap)

Neither project builds `main`. Each builds one branch of its own: the server `live-server`,
the app `live-app` (`"git": {"deploymentEnabled": ...}` in `backend/vercel.json` and
`frontend/vercel.json`; each project's Production Branch Tracking is set to the same branch).

After every merge to `main`, "Deployed Check" runs `tool/promote_live.py`: it moves a live
branch to the merged commit only when the files that side ships changed (everything under
`backend/` or `frontend/` except tests and Markdown), only once every check
`docs/dev/main-ruleset.json` requires has passed on that commit's exact tree ("Without waiting
twice" below), the server before the app, forward only and never below the rollback floor (`FLOOR` in the script). Each refusal is a red
run saying why. If the gate itself is broken, "Run workflow" on `main` with `skip_waits` skips
the two waits.

### Without waiting twice, and groups

Main repeats every check on a merged commit, which takes longer than the merge itself. The
release does not wait for that when `tool/live_proof.py` proves that every required check already
succeeded, at the first attempt, on exactly the merged tree: the pull request's own run when it held all of main, or a
joined branch's (below). Its docstring lists what a proof needs. **Any doubt waits for main's own
checks, as before**; so do, always, a migration and a change to what checks, builds or releases the
game (`tool/protected.py`: workflows, justfiles, hooks, libraries, build settings, and every tool that a required
check or the release runs). A tool none of them runs, such as filming, counts like any other file, and so do
a backend test set-up (conftest) and the app's `pubspec` files: the description says why those change (`tool/guard_edits.py`).

* **Main skips its own checks for a merge that takes this short way** (`tool/main_round.py`): the same files
  already passed them, and the run says "Proved by" with the links. Anything that waits runs them in full, to the
  end unless a newer merge replaces them. So does the first merge a day or 25 changes after the last full round,
  and every merge while the issue "main is red" is open. A test that fails only sometimes can show after the change
  is live: that issue then says that these files had passed before.
* **After a failed live check** only a way back takes it: exactly a tree that was live
  and passed its live check, not below the floor, no migration in between. About one release in ten has such
  a check of its own, so a way back mostly waits for main's checks like any other merge.
* **`just release` is the one way to merge**, for one change too (`tool/release.py`):
  - `just release --merge 477` merges it. It goes live quickly when its checks ran with all of main in it;
  - `just release 477 474` joins up to four green pull requests on a branch of their own, which GitHub
    checks once; `just release --merge 477 474` then merges them in that order, as one deployment. One
    change that lacks part of main is joined the same way;
  - tools go together, players' changes go together, never both in one group. A migration goes alone, and
    so does what the required checks or the release really run (`ALONE` in `tool/protected.py`); a
    tool that none of them runs, a backend test set-up (conftest) and the app's `pubspec` files ride with players' changes;
  - when the joined checks are red nothing merges, and `--merge` says who steps out.
* **Turns:** a merge replaces main's running checks, so a steady stream of merges would leave main never
  checked and nothing would go live. `just release --merge` refuses while main's own checks
  go on or are about to begin, or the release job still moves the live branches, and says who is first
  and how long is left; it waits for the try of the live game only while the last one failed, or after 20 changes without one. A
  way back after a failed live check does not wait. GitHub's auto-merge, `gh pr merge` and a
  merge by `gh api` keep no turns: the Bash guard refuses them and names the command to use.
* **Joined branches left over after a merge** do nothing. Only a person can delete them, on GitHub's branches page.
* **Always the slow way:** "Deployed Check" takes it by itself; `tool/promote_live.py --no-short-way`
  is the switch, should the proof itself ever be in doubt.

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
| `ALLOWED_HOSTS` | comma-separated. The settings add `VERCEL_URL` and `VERCEL_PROJECT_PRODUCTION_URL` themselves; every other address people use must be listed, or Django answers 400. Set today: `midnight-village-anthelion.vercel.app`, `midnight-village-api.vercel.app`, `midnight-village-git-main-anthelion.vercel.app` and the app's host `midnight-village-app-anthelion.vercel.app` (the socket origin check uses this list). Applies from the next build. |
| `CORS_ALLOWED_ORIGINS` | comma-separated origins of the app |
| `CSRF_TRUSTED_ORIGINS` | comma-separated (admin only) |
| `DB_CONN_MAX_AGE` | optional, default `0`. A nonzero value disables the instance pool. |
| `DB_POOL_SIZE` | maximum reusable connections per process, default `16`. Set to `0` to disable. |
| `DB_SSLMODE` | optional, default `require` |
| `ONUW_TIMER_QUEUE_TOPIC` | optional, default `onuw-timers` |
| `CRON_SECRET` | the timer sweep's secret (`Authorization: Bearer ...`); unset = the sweep refuses everything |
| `FIELD_REPORT_KEY` | optional: the owner's key to the phones' speed report (`GET /api/observe/report/`, header `X-Field-Report-Key`, sent by `just field-report` from the same variable on the owner's machine); unset = the report answers 404 to everyone (the summaries are still kept) |

No server secret lives in the repo. `DEBUG` is off (`backend/config/settings/vercel.py`), so the
harness endpoints answer 403.

## What the platform requires of the code

* Instances are short-lived and several run at once, so nothing is kept in a process: a timer
  is a row fired by a queue message (`backend/apps/core/timers.py`), presence is socket rows with
  heartbeats (`backend/apps/core/presence.py`), and the lazy repair (`backend/apps/onuw/repair.py`, on `GET /me/`
  and the socket's heartbeat) re-publishes what was lost. Under `memory` exactly one process is
  assumed.
* Socket sends go before the answer: an instance may be frozen once it has answered. A commit's
  messages go out as one batch (`backend/apps/core/channel_layer.py`).
* The timer sweep `/api/onuw/internal/sweep-timers/` is a backstop only: no `crons` entry is in
  the repo and Hobby crons run daily at most.
* Queue messages arrive up to about 1 s late, the same for every player; deadlines close that
  much after the stored `phase_deadline`.
* `vercel-queue` is a normal dependency (the build installs no extras); the subscriber
  (`backend/apps/core/queue_worker.py`, `[[tool.vercel.subscribers]]` in `backend/pyproject.toml`) takes
  an untyped `Message[Any]`; the build runs `migrate` (`[tool.vercel.scripts]`).
* `backend/config/settings/vercel.py` leaves `daphne` out of `INSTALLED_APPS` (it imports Twisted on
  every cold start).

Not yet seen on the live server: a socket closed at the function's maximum duration mid-game,
a silent death noticed by the presence check, the longest queue delay (the 3600 s phase limit),
a cold start after a long idle, many tables at once.

## Game action rollout

Deploy the server first. Check the opening beat and `actions` offer on a test game, then the app.
To stop new connections accepting actions, set `ONUW_SOCKET_ACTIONS=0` on the server and redeploy.
Already connected sockets keep the offer until they reconnect. The app build switch is
`--dart-define=GAME_SOCKET_ACTIONS=false`. Either side can keep gameplay on HTTP.

Before release, run the normal required checks and the socket action tests on PostgreSQL.
Run the full end-to-end harness, including `socket_votes_test.dart` and the vote socket scenario
in `ui_game_test.dart`. A changed tally, a second reveal, a private reply seen on a second
socket, or a confirmation shown for an uncommitted vote blocks release. Verify a dropped
reply gives one HTTP replay with the same tap time when HTTP answers. Check a disabled server
leaves HTTP usable. On a preview with the deployment's real socket and channel layer, repeat
a game on iOS and Android through a background/resume and a network change during voting.

After rollout, compare `just field-report --commit <sha>` by device. The vote rows count picks
and locks separately. `socket` counts first attempts, `accepted` successful private replies,
`fallback` the first switch to HTTP for a tap, and `http` starts without a socket offer.
These counts can straddle summaries. Replacement by a newer tap, a stage change or a state
update can end a pending tap without a reply. Use the tally and lost-tap counters to assess
delivery. No target, player, request id or game id is recorded.

### Simultaneous reconnects

The Redis queue for a worker is shared across its tables. A simultaneous burst can fill it
even if each phone is keeping up. The worker queue holds 512 messages and each phone's
buffer holds 100. An “over capacity” log means messages were dropped. Check the reveal and
results on each phone even when every individual vote got a private reply.

On each server instance, game socket registration and cleanup use two single-thread workers.
The same game uses the same worker for both tasks so a cancellation cannot unregister a socket
before its registration finishes. Database row locks still coordinate separate instances.

A process allows six socket actions at once and four handshake reads. Each ASGI event
loop runs up to six HTTP POST handlers at once. Django runs the synchronous middleware,
view and response rendering together on the request thread. These jobs share a pool of
up to 16 database connections per process, including reads and timers. The pool starts empty, checks connections before reuse,
uses a five-second checkout timeout and shrinks when idle (15-second idle setting).
Keep the pooled provider URL. Check the provider connection budget across all instances,
including overlapping deployments. Verify a vote after an idle function resumes and check
for pool timeouts. To disable local reuse set `DB_POOL_SIZE=0` with `DB_CONN_MAX_AGE=0`.

For a staging rehearsal, split ten tables across two instances and interrupt connections
while players change picks. Reconnect to the other instance and replay the same picks over
HTTP. Send the older choices late, then lock together. Require the same final votes on every
phone and in storage, one reveal and one result per listener, no leaked private answers and
no dropped messages. Measure time to the HTTP answer separately from time to a new socket offer.

## Request limits

Four kinds of request are limited, all open to anyone without signing in: making a guest
(`sign_up`, 60 a minute), the players-online number (`online_stats`, 600 a minute), the
phones' speed summaries (`field_summary`, 600 an hour) and the owner's report of them
(`field_report`, 60 an hour, on its own allowance: "Seeing the live app" below).
Nothing a table does in a game is limited. They are there to stop one runaway script
filling the database with guests, not to police players: friends at a table share one
address, so the allowance is several tables all retrying at once
(`backend/tests/core/test_request_limits.py` seats them). The count is per address, and the
address is the one Vercel writes itself (`x-vercel-forwarded-for`). It counts only when it
is exactly one valid address; anything else shares one allowance, so a made-up header
buys nothing. An IPv6 caller is counted by network (/64). The count lives in each server
instance's own memory, so under load the real ceiling is the allowance times the number
of instances: good enough for its job, and no shared store is needed.

## The app (web and Android)

* **Web**: root `frontend`, build `bash tool/vercel_build.sh` (fetches the pinned Flutter,
  builds with `ENV=prod` and `API_ORIGIN`, writes `/commit.txt`), output `frontend/build/web`.
  The build is `flutter build web --wasm --release --no-web-resources-cdn`: it holds both the
  WebAssembly build, drawing on its own thread, and the JavaScript one. Flutter's loader picks
  WebAssembly where the browser runs it (Chrome and Edge on Android and desktop, cross-origin
  isolated: `frontend/vercel.json` gives COOP `same-origin` and COEP `credentialless` to every
  address but `/.well-known/` and `/app`) and JavaScript elsewhere (Safari, Firefox, a browser
  with no WasmGC). A WebAssembly build that fails to start (its load or its engine's start),
  before its first picture, starts the JavaScript one at once (`frontend/web/flutter_bootstrap.js`;
  no timer, nothing shown), and that phone opens the same build in JavaScript until the next
  deploy. A start that hangs without failing is not caught (that needs a timer). A failed
  build fails the deploy. Known risk: flutter/flutter#190039, fixed in Flutter 3.50.
  `just web-smoke` runs the Vercel build and opens it in Chromium, those phones too; the check
  after each merge (below) reads the live page's `_flutter.buildConfig` and fetches every file
  of both builds it names. `frontend/vercel.json` sends every path that is not under `/assets/` and has no extension to
  `index.html` (so `<origin>/join/<code>` opens the app) and answers a missing file with a real
  404. `API_ORIGIN` is a project variable (`https://midnight-village-anthelion.vercel.app`).
  Production address `https://midnight-village-app-anthelion.vercel.app`, branch `live-app`.
* **The server must know the app's address**: its host in `ALLOWED_HOSTS` and its origin in
  `CORS_ALLOWED_ORIGINS`, then a server redeploy.
* **The toolbar**: a build with no `ENV` is prod and has no `/debug` toolbar;
  dev is explicit (`--dart-define=ENV=dev`, which the just recipes, the harness and CI pass).
  `frontend/tool/vercel_build.sh` also runs `frontend/tool/check_release_has_no_debug.sh` on `frontend/build/web` and fails the deploy if the toolbar is in it.
* **Removing or renaming a file the app draws, and a new build reaching an open tab** (owner: reload only when nobody
  waits): `frontend/docs/app-rules.md`, "An app left open". The installed Android app never reloads; it only talks to
  a newer server, which is one more reason every server change is deploy-safe.
* **Upgrading Flutter**: from 3.41 Flutter's service worker removes itself (flutter/flutter#156910), so
  the worker is ours: Flutter 3.38's, in `frontend/web_worker/`, written into each served build by its
  `fill.cjs` (`vercel_build.sh`, the smoke). Its install differs: it downloads the
  build that phone runs (WebAssembly or JavaScript, noted by the page; both when nothing is noted), a file
  the phone holds unchanged is not sent again, and it starts from an empty temporary cache. It keeps a first visit's
  files whose ETag is the MD5 (Vercel), those still arriving as it takes the page too. An engine change can start one open with the new
  bootstrap and the old cached `main.dart.js`: check it with `just web-smoke` and a slow
  `main.dart.js` before shipping.
* **Android**: `API_ORIGIN=<server> PUBLIC_ORIGIN=<web app> tool/build_android.sh`
  (`just build-android`; Android SDK platform 36, build-tools 36.0.0, `ANDROID_HOME`). Hand out
  `app-arm64-v8a-release.apk`. A release build stops without an https `PUBLIC_ORIGIN` with no
  path (the script and `android/app/build.gradle.kts` both refuse).
* **The signing key is public, on purpose** (owner, 22 November 2026: keep it in the repo; the app is not
  sent to the play store yet, custom installs only, and it is rotated when publishing): `frontend/android/release-key/`. Replace it with a private key kept as a build
  secret before any store release. An APK signed with another key does not update in place:
  uninstall once.
* **Table links open the installed app**: the manifest's `https://<PUBLIC_ORIGIN host>/join/`
  filter and `frontend/web/.well-known/assetlinks.json` (a test fails if it and the key
  disagree). A new web origin needs an APK built with it.
* **The scanner** decodes natively where the browser can and otherwise loads zxing-wasm from the
  app's own files (`frontend/web/zxing`, pinned by `frontend/tool/zxing_wasm.sh --check`), never
  from a CDN.
* **Deployment Protection is off on both projects** so phones need no Vercel login.

## Android app download

`.github/workflows/android-download.yml` builds the arm64 APK on every push to `main` that
touches `frontend/**` (and by hand) and replaces `midnight-village.apk` on the rolling release
`android-latest`: `https://github.com/doodla/midnight-village/releases/download/android-latest/midnight-village.apk`.
`<app origin>/app` redirects there (`frontend/vercel.json`); 01 shows "Get the app" in an
Android browser only. It is not a required check; a failed build leaves the previous file.
`.claude/guardrails/tests/test_workflows.py` holds its token rules.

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
apart: one issue, "the live game may be down", names the part; still down at the next look, or a part only the owner
can mend, and the owner is put on it (`tool/live_watch.py`). Failed once: a line on the closed issue "live watch:
hiccups". Cost: five guest rows and Neon awake about 7 minutes a run. It does not prove the phone's side of an event,
the game socket, queue timers or a night action.

## Seeing the live app (observability)

Nobody copies a report by hand: the live app measures itself, and the numbers land where the owner can look
(both projects are on Hobby).

- **Speed Insights (Vercel, free on Hobby)**: the browser's own Core Web Vitals from real phones, INP among them.
  The app loads Vercel's `/_vercel/speed-insights/script.js` after its start, on a build with a commit only
  (`frontend/lib/core/perf/vercel_insights_web.dart`). Where: the app project's **Speed Insights** tab: the Real
  Experience Score by route (the separate INP, LCP and CLS numbers are the paid Plus).
- **Web Analytics (Vercel, free on Hobby, 50,000 events a month)**: page views by route, device and country.
  The script loads beside Speed Insights; it counts nothing until the owner presses **Enable** on the app project's
  Analytics tab (no tool or project setting does it). Custom events are Pro only.
- **What either is told of the address**: the route pattern, never what fills it (`insights_route.dart`):
  `/join/<code>` is `/join/[code]`, `/game/<id>` is `/game/[id]`, anything else the app does not route is
  `/[other]`, and the query goes. Speed Insights reads `data-route`/`data-path` on its tag (kept current through the
  Navigation API, else the app's own `pushState`/`replaceState`); both scripts' `beforeSend` rewrite the address again.
  The page's referrer policy is `strict-origin` (`frontend/web/index.html`), so no request's `Referer` names the address either.
  `just web-smoke` checks what the two scripts really send for a table's link (recorded copies of them,
  `frontend/tool/web_smoke/vercel/`). Vercel's host itself still serves, and logs, `/join/<code>` when a phone opens
  a link, like any page. Their intake (`/_vercel/...`) is Vercel's own and is not caught by vercel.json's rewrite;
  the service worker passes it to the network (it is not in the worker's file list). There is no CSP.
- **The phones' own numbers (our server)**: the app's field recorder runs quietly on the live app (it draws nothing). It
  sends a summary of a few KB with `navigator.sendBeacon` at each game's end (once the end board has been at rest a
  second, never as someone taps Play again) and one of the play before the tab is hidden
  (`frontend/lib/core/perf/field_summary.dart`, `field_beacon.dart`). Per kind of tap up to 16 values of each leg (finger
  to first frame, request left, answer, applied, shown), frames per screen, screen changes, requests with
  `Server-Timing`, cold starts, and a few coarse facts of the phone. A build with no commit sends nothing. Measuring can
  never change what the app does: every hook goes through a guard that drops whatever the recorder throws
  (`GuardedRecorder`), and `--dart-define=FIELD_QUIET=true` runs the tests and the harness with it on.
- **What the server keeps** (`backend/apps/observe/`, `POST /api/observe/summary/`): one row per summary, 8 KB at most,
  limited per address, stamped to the hour, cleared after 30 days or beyond the newest 2,000. Every label is made of
  the closed lists' words (`vocabulary.py`: the app's screens, controls, socket events, this server's routes with ids
  as `·`), so no name, role, code or id can be kept; of the phone only "android chrome" and the like, pixel ratio,
  cores, memory, renderer, `isolated` and `fallback`, how often it froze or its page died mid-game, and what failed or was lost, as counts.
- **Reading them is the owner's only**: a summary sent mid-game says which screens and controls one phone used, which
  can tell what it did at night, so `GET /api/observe/report/` answers 404 unless the request carries the server's
  `FIELD_REPORT_KEY` (an environment variable; unset, the report is closed to everyone and the summaries are kept).
  With the key on both sides, `FIELD_REPORT_KEY=... just field-report` (`tool/field_report.py`) prints the
  last summaries merged; its options and parts: `backend/apps/observe/README.md`.
  `backend/tests/core/test_open_routes.py` checks every route: no 5xx for a hostile body or address, and nothing a caller sends comes back
  to anyone without an account.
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
- **A migration that moves or fills data gains a case in `backend/tests/test_migrations.py`** (`just test-migrations`, about 5 s):
  old-shape rows seeded through the historical models, migrated forward, asserted, the old code's INSERTs run
  (`backend/tests/old_code.py`: never add columns to them), then back and forward again.
- **A new socket event type reaches instances that have no handler:** consumers extend `core.consumers.TolerantJsonWebsocketConsumer`,
  which drops an unknown type with a warning (and raises in tests, so a misspelled type still fails).
- **Rolling back past practice players** (code without `backend/apps/core/practice.py`): first close every table with a
  `LobbyMember` whose username starts with `practice-`, or the old code could hand a table to one.
