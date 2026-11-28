# Running the backend on Vercel

Status: **deployed and played end to end on 19 November 2026** (Vercel project
`midnight-village`, a preview deployment). See "Verified by the first deploy" and
"Still unverified" below. Everything here follows the facts measured on a throwaway
FastAPI project and Vercel's docs (Django ASGI + Channels WebSockets are supported).

## Why this needed changes

On Vercel the backend runs as short-lived function instances, several at once, started
and stopped at any time. Three things assumed one long-lived process and were replaced:

| Was | Is now |
|---|---|
| `threading.Timer`s in memory (`timers.py`) | **Durable timers**: a `ScheduledTimer` row per timer, fired by a Vercel Queue message |
| Socket **counts** zeroed at every process start | **Socket rows** with heartbeats; nothing is reset at start-up |
| `backend/config/asgi.py` ran start-up recovery on import | Skipped for the queue backend (and `ONUW_RECOVER_TIMERS_ON_START = False`) |

Local development, the tests and the debug harness keep the `memory` backend
(`ONUW_TIMER_BACKEND = "memory"`, the default) and need no Vercel account.

## Which pushes deploy (and the daily cap)

Neither project builds `main`. Each builds **one branch of its own**: the server project
`live-server`, the app project `live-app`. `backend/vercel.json` and `frontend/vercel.json`
carry `"git": {"deploymentEnabled": {"<its branch>": true, "**": false}}`, so Vercel creates no
deployment for a push to any other branch. Each file sits in its project's Root Directory
(`backend`, `frontend`). In each Vercel project, Settings, Environments, Production, **Branch Tracking** is that
same branch (`live-server`, `live-app`): set by the owner, once.

After every merge to `main`, the "Deployed Check" workflow runs `tool/promote_live.py`, which
moves a live branch to the merged commit **only when the files that side ships changed**:
everything under `backend/` (or `frontend/`) except its tests and its Markdown. A merge that
touches only tests, docs, tooling or samples moves neither and costs no deployment; a server
change costs one, not two. The script compares with what the branch holds, so a run that was
cancelled is made up by the next one. Over the 24 hours in which this was written, 49 merges
cost 98 deployments; with this they would have cost 35.

It moves nothing until **every check `docs/dev/main-ruleset.json` requires has passed on the
merged commit** (as a run of GitHub Actions; up to 45 minutes): two pull requests that were each
green can break each other once both are in. When both sides change, it moves `live-server`
first and `live-app` only once `/api/health/` serves the commit `live-server` holds, so a new
app never talks to an old server. A live branch only moves forward along main, and never to a
commit below the rollback floor (`FLOOR` in the script). Each refusal is a red run that says why
and what fixes it; nothing moves. If the gate itself is broken, "Run workflow" on `main` with
`skip_waits` ticked skips the two waits (forward-only and the floor still hold).

* **Daily cap**: Vercel's Limits page lists 100 deployments created per day on Hobby (a
  86400 s window; once hit, wait for it to pass). Every deployment created counts, preview or
  production, on each project. Vercel's monorepo docs say builds canceled by an Ignored Build
  Step still count, which is why this uses `git.deploymentEnabled`, not `ignoreCommand`.
* **Going live** is a merge to `main` that changes what a side ships: one deployment for
  that side. Nobody pushes to `live-server` or `live-app` by hand: the Bash guard refuses it
  (`.claude/hooks/push_rules.py`), and GitHub's rulesets on the two branches
  (`docs/dev/rulesets/`) let only the release job's key move them, forward only.
* **A one-off preview** of a branch: run `vercel deploy` from a checkout linked to the project
  (the CLI creates the deployment itself). It still counts toward the cap, and the backend
  needs the new address in `ALLOWED_HOSTS`, so only when a preview is really wanted.

## Resources to create

1. **Postgres** (any provider; use the **pooled** connection string).
2. **Redis** for the Channels layer (`channels_redis`), e.g. Upstash / Vercel Marketplace.
3. **Vercel Queues** (the topic `onuw-timers` is created by publishing; subscriber below).

## Environment variables

| Variable | Notes |
|---|---|
| `DJANGO_SETTINGS_MODULE` | `config.settings.vercel` (the queue subscriber defaults to it; the ASGI app needs it set) |
| `SECRET_KEY` | required |
| `DATABASE_URL` | required, `postgres://user:pass@host:port/db` (pooled) |
| `REDIS_URL` | required (`rediss://...`) |
| `ALLOWED_HOSTS` | comma-separated. The settings add `VERCEL_URL` (the per-build address) and `VERCEL_PROJECT_PRODUCTION_URL` (one production domain) themselves; every OTHER address people use must be listed here, or Django answers "Bad Request (400)". Currently set on the project: `midnight-village-anthelion.vercel.app`, `midnight-village-api.vercel.app`, `midnight-village-git-main-anthelion.vercel.app` and the app's own host `midnight-village-app-anthelion.vercel.app` (it must stay: the socket origin check uses this list); a dead working-branch alias, `midnight-village-git-ccr-2435dc07-33z3jn-anthelion.vercel.app`, is still set and is to be removed. A custom domain needs adding, and the change only applies to the next build. |
| `CORS_ALLOWED_ORIGINS` | comma-separated origins of the app (answers to them expose the `Date` and `Server-Timing` headers: `CORS_EXPOSE_HEADERS` in the base settings, not an env var) |
| `CSRF_TRUSTED_ORIGINS` | comma-separated (admin only) |
| `DB_CONN_MAX_AGE` | optional, default `0` (do not hold connections between requests) |
| `DB_SSLMODE` | optional, default `require` |
| `ONUW_TIMER_QUEUE_TOPIC` | optional, default `onuw-timers` |
| `CRON_SECRET` | shared secret of the timer sweep endpoint (`Authorization: Bearer ...`); unset = the endpoint refuses everything |
| `FIELD_REPORT_KEY` | optional: the owner's key to the phones' speed report (`GET /api/observe/report/`, header `X-Field-Report-Key`, sent by `just field-report` from the same variable on the owner's machine); unset = the report answers 404 to everyone (the summaries are still kept). Not set today |

No secrets live in the repo. `DEBUG` is forced off, so the debug harness endpoints
(forced assignment, oracle, fire-timer) answer 403.

## Files

* `backend/config/settings/vercel.py`: the settings above, `ONUW_TIMER_BACKEND = "vercel_queue"`.
  It leaves `daphne` out of `INSTALLED_APPS` (its app only adds a `runserver`, and
  loading it imports Twisted): importing the app on a cold start went from 0.37 to
  0.44 s to 0.24 to 0.31 s here (25 November 2026). What is left is Django, the models,
  psycopg and DRF, which every request needs.
* `backend/pyproject.toml`: `vercel-queue` is a normal dependency, so the build installs it;
  `[tool.vercel.scripts] build` runs `migrate` on every build; and
  `[[tool.vercel.subscribers]] entrypoint = "apps.core.queue_worker"`.
* `backend/apps/core/queue_worker.py`: the subscriber (`@subscribe(topic="onuw-timers*")`).
* Migrations to run on deploy: `python manage.py migrate --noinput` (core 0006, 0007;
  onuw 0004, 0005, 0006, 0007).

## Socket messages

`channels_redis` sends one group message in four Redis round trips, one after another,
before the answer leaves; a tap that closed the talk sent three (twelve round trips). The
live layer is `apps.core.channel_layer.BatchingRedisChannelLayer`: the messages of one
`send_after_commit` call go out in one pipeline (every group's members) and one script
(every push), two round trips whatever they hold. Each socket still hears them in the
order given (rising scores, also for a socket in two groups), and Redis holds exactly
what `group_send` writes, so an instance on the previous build reads them as its own.
Separate calls in one commit stay separate and in order (a timer change may sit between
them). The direct sends of the lobby views (join, leave, settings, the deal's
`game_started`) still use `group_send`. Sends stay before the answer: a function instance
may be frozen once it has answered, so a send left for after could be lost.

## How timers work

A timer is a named job with JSON params (`night_window`, `discussion_deadline`,
`voting_deadline`, `grace_expired`, `host_handover`, `presence_check`) due at a time.

1. `timers.schedule(key, delay, job, params)` (always after the DB commit) upserts the
   `ScheduledTimer` row with a **fresh random token** and publishes `{key, token}` with
   `delay` (rounded up to whole seconds, so a message is never early).
2. When a message arrives, `timers.fire(key, token)` locks the row and runs the job only if
   the row still exists **with that token** and is due (2 s of clock skew tolerated). It
   deletes the row in the same transaction. So: a **stale token** (the timer was
   rescheduled), a **cancelled key** (row deleted; a queued message cannot be cancelled), or
   a **duplicate delivery** (at-least-once) does nothing, and two instances cannot both run
   it. The job's own phase / window checks are a second guard.
3. A message that arrives early beyond the skew tolerance is re-sent with the remaining
   delay instead of running early.
4. **A failing job keeps its timer.** Every job logs and re-raises, so `fire` rolls back
   and the row survives. The worker then raises the SDK's `RetryAfter(15)` (up to 5
   deliveries, by `message.metadata.delivery_count`); after that it drops the message and
   the row waits for the sweep. (Memory backend: retried after 5 s, at most 5 attempts.)
5. **Lost publications.** The row stores `published_at`, set only after the send returned.
   A row unpublished for more than 5 s (the instance died between the row and the send, or
   the send failed) does not count as scheduled, so the lazy repair re-publishes it
   (`backend/apps/onuw/repair.py`: `ensure_timers` and then `timers.sweep` for that game's keys,
   and a practice seat's lost move). It runs on every `GET /me/`, and on the socket's
   heartbeat: every 15 s the game's oldest open socket runs it once for its game (until
   the results), so an untimed stage whose timer was lost moves on even when no phone
   reads. A repair that fails is counted in the owner's report (`repair_failed`, the
   report's `server`), since the runtime logs keep only an hour. The sweep
   also re-sends, with the SAME token (a duplicate is harmless: only one claim runs), rows
   more than 5 s past due whose message evidently never ran, at most every 30 s per row.
6. **Cron.** `GET` or `POST /api/onuw/internal/sweep-timers/` sweeps every timer. It
   answers 403 unless `Authorization: Bearer <CRON_SECRET>` matches the `CRON_SECRET`
   environment variable (Vercel Cron sends exactly that header on its GET); with no secret
   configured it always refuses. Vercel Cron's minimum interval depends on the plan (hobby
   plans are limited to daily runs), so the lazy repair (on `GET /me/` and on the socket's
   heartbeat) is the primary repair and the cron is a backstop for games with no socket open. NOTE (open): the cron
   entry itself (the `crons` of a vercel.json) is not in the repo.
7. **One clock.** `due_at`, `last_seen`, the staleness cutoff and every due / freshness
   comparison use the database clock, so instances with skewed clocks agree on who is
   connected and what is due.
8. A night that was committed but never opened (instance died between creating the game
   and opening its first window) cannot happen on start any more: the first window opens
   in the same transaction as the game. A legacy / crashed one is opened by the next
   `GET /me/` once it is 15 s old.

Nothing stays in the process, nothing is re-armed at import, and `recover_timers` /
`run_startup_recovery` are never run under this backend.

### Measured queue lateness

Measured on a throwaway FastAPI project: 30 messages with delays of 1 to 30 s arrived
**0.18 to 0.30 s late when warm and up to 1.0 s late on a cold start**. Effects:

* Deadlines close up to ~1 s after the stored `phase_deadline` (clients show the stored
  deadline). The lateness is the same for every player; no player's action changes it.
* The Doppelganger window is one message of exactly `night_doppelganger_window_seconds`
  whatever she did (one `night_window` message per window; her look and follow-up never
  reschedule it), so its length still says nothing about her under either backend.
* The deferred minimum-length close is a message too; it re-checks readiness when it fires.

## How presence works

One row per open socket (`SocketPresence` for a game socket, `LobbySocket` for a lobby socket: user, game or lobby, unique `channel_name`,
`connected_at`, `last_seen`). The consumer inserts it on connect, deletes it on a clean
disconnect, and refreshes `last_seen` every 15 s (`ONUW_PRESENCE_HEARTBEAT_SECONDS`; each
beat is a short DB call that releases its connection). A user is **connected** while a row
was seen within 40 s (`ONUW_PRESENCE_STALE_SECONDS`).

**Silent deaths** (an instance is killed and never runs `disconnect`): when a row is created
or refreshed a durable `presence_check` timer is ensured for that user and scope, due at
`last_seen + 40 s`. A heartbeat does not write it; when it fires early it re-arms itself, so
about one timer write per 40 s per socket. When it fires and the user has no fresh row it
deletes the stale rows and runs exactly the clean-disconnect code path (the
`player_presence` event, the grace timer, the host handover clock). The grace period and the
handover period count from the moment the death is noticed (so up to ~40 s after the last
heartbeat, then the usual 25 s / 60 s).

WebSocket connections close when the function reaches its max duration; the app already
reconnects, which is a normal disconnect + connect to the presence rows.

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

## Single process still assumed anywhere?

Under `vercel_queue`: nothing. Under `memory` (dev, tests, harness, `just dev`): exactly one
process, because its timers are threads in that process.

## Verified by the first deploy

A three-player game was played against a preview deployment over the real API and
WebSockets (guests, lobby, deal, night, talk, vote, results, play again):

* Vercel finds the ASGI app from `ASGI_APPLICATION` with the Django framework preset and
  `backend` as the root directory; no `[tool.vercel] entrypoint` is needed.
* The subscriber is found from `[[tool.vercel.subscribers]]`. Its handler must take an
  UNTYPED message (`Message[Any]`): a bare `dict` is rejected at build time and a typed
  payload needs pydantic.
* `vercel-queue` must be a normal dependency (the build does not install extras).
* `[tool.vercel.scripts] build = "python manage.py migrate --noinput"` runs at build time
  with database access; the build then runs `collectstatic` itself.
* The Marketplace stores set `DATABASE_URL` (pooled Neon) and `REDIS_URL` (Upstash) under
  exactly those names.
* Timers through the queue: a 12 s night window closed 12.5 s after the deal and a 15 s
  talk ended 15.5 s later; the topic name matches the `onuw-timers*` pattern.
* Lobby and game sockets connect (JWT in the query string), presence events arrive, and
  events fan out to every player through Redis.

Deployment Protection is on for every non-custom domain, so phones cannot reach a preview
URL without signing in to Vercel. A custom domain, or changing that setting, is needed
before real players can use it.

## Still unverified

* Behaviour at the function's maximum duration (a socket being closed and reconnecting
  mid-game), and a silent socket death noticed through the presence check.
* A deck with the Doppelganger (the fixed first window) and a dropped player's grace period.
* The maximum queue delay (the longest timer is the 3600 s phase limit).
* The timer sweep cron: no `crons` entry exists yet, and the minimum interval depends on
  the plan.
* Cold-start cost after a long idle period, and many tables at once.
* The app on a real phone and in a real browser against the live server (the server side is played end to end; the app screens are not yet).

## The app (web and Android)

* **Web**: its own Vercel project `midnight-village-app`
  (root `frontend`, build `bash tool/vercel_build.sh`, output `frontend/build/web`, `frontend/vercel.json` sends app routes (any path that is not under `/assets/` and has no file extension) to `index.html`, so a table's link, `<origin>/join/<code>`, opens the app on a cold load, while a file that is not there (`/assets/...`, anything with an extension) is a real 404, never the app's page; the app uses the path URL strategy, no `#`).
  Vercel's builders have no Flutter, so the script fetches the pinned version and builds with `--dart-define=ENV=prod --dart-define=API_ORIGIN=<server origin>`.
  Flutter's service worker (offline-first, Flutter 3.38's default) serves repeat visits from its cache.
  `web/flutter_bootstrap.js` is inlined in `index.html`, which the worker always fetches from the network first, so the page always knows the deployed build.
  A first visit loads at once and registers the worker only once the app's own start is in
  (01's picture and the secrets' art, `frontend/lib/core/web/start_done_web.dart`), never waiting for it;
  that visit is not cached by it, so the first return still revalidates its files.
  A returning phone after a deploy has Flutter's loader update the worker before the app loads, for at most 4 s:
  if the new worker is in within that, the phone runs the new build on that first open;
  if not (a slow line), the old worker still serves the cached app for that one open, and the next open runs the new build.
  `just web-smoke` (`frontend/tool/web_smoke/`, CI job "Web page smoke") builds the page twice and checks a first visit, a return and a deploy in Chrome.
  **Removing or renaming a file the app draws.** The new worker drops from its cache every file the new build does not list, the moment the new build arrives,
  but a tab or installed app left open keeps running the old code, which asks the server for it and is answered with the app's page (no picture).
  So a picture a screen stops drawing stays in `frontend/assets` as a copy of its successor (`ArtSet.retired`, `frontend/lib/design_system/skin/art_set.dart`) until no
  phone runs a build that draws it. 23 November 2026:
  the single `werewolf.webp` replaced by three portraits left an open app with an empty Werewolf;
  a reload fixes one, the kept copy prevents it.
  **Upgrading Flutter.** From 3.41 Flutter drops this worker (flutter/flutter#156910):
  the page then needs long cache headers on hashed files (`--web-content-hash`) in `frontend/vercel.json` instead.
  Any upgrade that changes the engine has one more risk:
  a phone whose worker update misses the 4 s runs the NEW inlined bootstrap (new engine revision, new CanvasKit) with the OLD cached `main.dart.js` for that one
  open, which can fail to start; the next open is the new build.
  Check that case with `just web-smoke` and a slow `main.dart.js` before shipping an engine change.
  `API_ORIGIN` is a project environment variable (currently `https://midnight-village-anthelion.vercel.app`).
  Production address: `https://midnight-village-app-anthelion.vercel.app`;
  production branch `main`.
* **The server must know the app's address**:
  add its host to `ALLOWED_HOSTS` (the socket origin check uses it) and its origin to `CORS_ALLOWED_ORIGINS` on the server project;
  both are set for the address above. A new app address needs both, then a server redeploy.
* **The toolbar**: a build with no `ENV` is prod and has no `/debug` toolbar;
  dev is explicit (`--dart-define=ENV=dev`, which the just recipes, the harness and CI pass).
  `frontend/tool/vercel_build.sh` also runs `frontend/tool/check_release_has_no_debug.sh` on `frontend/build/web` and fails the deploy if the toolbar is in it.
* **Android** (sideloaded APK): `API_ORIGIN=<server origin> PUBLIC_ORIGIN=<web app origin> tool/build_android.sh` (`just build-android` in `frontend/`), which
  runs `flutter build apk --release --split-per-abi --dart-define=ENV=prod --dart-define=API_ORIGIN=... --dart-define=PUBLIC_ORIGIN=...` with the Android SDK
  (platform 36, build-tools 36.0.0) installed and `ANDROID_HOME` set.
  The web app's production origin is `https://midnight-village-app-anthelion.vercel.app` (above).
  The main manifest declares INTERNET (Flutter adds it only to the debug manifest);
  the scanner's plugin adds CAMERA.
  * **Which file to hand out:** the workflow publishes the arm64 one ("Android app download", below);
    by hand it is `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (nearly every phone since 2017).
    `app-armeabi-v7a-release.apk` is for old 32-bit phones and `app-x86_64-release.apk` for emulators.
    They are split by processor because one universal APK holds all three and is about 72 MB
    (sizes of each: see the build's own listing; the script prints them).
  * **`PUBLIC_ORIGIN` is required for a release build.** Without a public https origin the app would draw no QR code and share no link, so the build stops,
    saying what to pass: the script checks both origins first
    (`PUBLIC_ORIGIN` is an origin only, no path, query or fragment: the manifest opens `<host>/join/` links, which a path would put out of reach), and
    `android/app/build.gradle.kts` stops any release task whose `--dart-define=PUBLIC_ORIGIN` is missing, not https or has a path
    (debug builds and tests are not affected: they need none).
  * **The signing key is public, on purpose**
    (owner's decision, 22 November 2026: "Just put it in the repo ... App is not being sent to the play store yet. Custom installs only. We'll rotate it when publishing"):
    `frontend/android/release-key/` (keystore, `key.properties`, README).
    Release builds sign with it; anyone can sign an app with it;
    **replace it with a private key kept as a build secret before any store release.** The app id is unchanged (`com.midnightvillage.midnight_village`).
    An APK signed with the old debug key does not update in place (Android refuses a new key over an old one), so anyone with an older APK **uninstalls once**.
  * **Table links open the installed app** (Android App Links):
    the manifest's `https://<PUBLIC_ORIGIN host>/join/` intent filter
    (`autoVerify`; the host comes from the same `PUBLIC_ORIGIN`, never written in the manifest) and the web app's `/.well-known/assetlinks.json`
    (`frontend/web/.well-known/`, served as application/json by vercel.json) naming the package and the key's SHA-256
    (`09:0C:3F:15:6B:0D:B8:95:43:A1:FB:8C:80:AD:45:07:27:34:C5:2B:CB:B6:7B:89:68:A6:4D:2F:F7:E6:3B:A7`; a test fails if the file and the key disagree).
    The file holds no origin: it is the same for any host that serves it.
    Android checks it when the app is installed;
    with the app not installed (or not verified) the link opens in the browser, which is the web app.
    A new web origin needs an APK built with its `PUBLIC_ORIGIN`.
  * **The scan action** (01 "Join a table") uses the camera inside the app:
    Android through CameraX and ML Kit (the `mobile_scanner` package, BSD-3; the barcode model is bundled in the APK, so no Play services download), the web
    through the browser's `getUserMedia`, which needs https (localhost counts) and the player's permission.
    Browsers with a built-in barcode detector (Chrome on Android, Safari 17 and later) decode natively.
    The others (Firefox, Safari before 17, desktop Chrome on Windows and Linux) load a decoder, zxing-wasm 3.1.6
    (MIT; about 40 KB of script and a 947 KB .wasm), **from the app's own files** `frontend/web/zxing` the first time the scanner opens:
    nothing from a CDN, no third-party request.
    The pin, the licence and how it was made:
    `frontend/tool/zxing_wasm.sh` (`--check` verifies it).
    The web app's own `main.dart.js` grows by 93 KB (27 KB gzipped) for the scanner.
    Refused, no camera or an insecure page: one line and typing.
* **Deployment Protection is off on both projects** so phones need no Vercel login.

## What an open app does when a new build goes live

**Before (what an old tab did, read from Flutter 3.38's generated `flutter_service_worker.js`).**
The worker installs and activates at once when the page registers a new `?v=` (it calls
`skipWaiting()` itself, and `clients.claim()`), but a tab already open keeps running the code it
was loaded with: nothing told it. On activation the worker deletes every cached file the new
build does not list or whose hash changed. Its fetch handler answers a file only if the NEW build
lists it, cache first; anything else "falls to the network". The host used to answer an unknown
path with `index.html` (every path was rewritten), so an old tab asking for a picture the new
build removed (`werewolf.webp`, 23 November 2026) got a page of HTML: a blank box. A returning
tab with a fresh page load is fine (the page's loader updates the worker, up to 4 s; see "The
app" above); an open one was never updated.

**Now (`frontend/lib/core/update/`, the rule in `frontend/lib/features/game/domain/reload_rule.dart`).**
- The app knows its own build: the commit, `--dart-define=BUILD_COMMIT=<sha>` from
  `frontend/tool/vercel_build.sh` (a local run, a test and the installed app are `local` and never look).
  The live build is `/commit.txt` (the same script writes it), read with `cache: no-store`; the
  worker lists no such file, so it always reaches the network. The server's `/api/health/`
  `commit` is not used: the page's own host is the one that must agree.
- It looks once when the app starts, when the tab is visible again (`appResumesProvider`), when
  something smells of a stale build (a picture that will not decode or a file that will not
  load; an API call answered with a page or a non-JSON 404: `StaleSmell`), and every 5 minutes.
  One tiny request each; resume and smell looks are never closer than 10 s apart.
- A different live build reloads the page at the next SAFE moment, by the one rule
  `mayReloadNow`: never while a `playerRequest` is out (`playerRequestsOut`), a game tap is
  queued, in flight or unsent (`Outbox.hasTapsOnTheWay`), a host's change is on its way, a name or
  code is typed on 01 (`JoinDraft`; it is also kept in the tab's `sessionStorage` and restored
  after any reload), text is in the focused field, or the camera scanner is open. Then (owner,
  24 November 2026, "Reload only when nobody waits") **at once only on 01**, and **everywhere else
  only when the tab becomes visible again after being hidden for more than 5 seconds** (the
  "back after a while away" notion the resume already had, `NewBuild.awayFor`), and nothing is in
  flight. Everywhere else is the table (02, 03), "You're at another table." and a running game
  (04, the night board, 08, 09, the count 10): never because a screen changed, a build was learned
  of or the timer ran, so reaching the table after "play again" never stalls a restart on a full
  reload. Known and accepted cost: a phone left open at the table across several games keeps the
  old build until it is hidden and comes back, or reaches 01. Nothing is shown or said.
- Before reloading the page asks its service worker to update (`registration.update()`) and waits
  for the new worker to take over (the generated worker skips waiting and claims its clients),
  for at most 10 seconds (`renewWorker`). Nothing is unregistered and no cache is deleted, so a
  connection that drops at that moment leaves the old app running, never the browser's offline
  page; if the worker does not take over in time the app leaves everything as it is and tries
  again at its next look. The reload then fetches the page (`no-cache`) and the files from the new
  worker. The app then opens as it does cold: `/me/table/` and the seat kept on the device
  (`LastSeat`) put a seated player back on the same screen (tests: `new_build_restore_test.dart`
  for a waiting table, the night, the talk, the vote and the count).
- No loop: the build reloaded for is kept for THIS TAB (`sessionStorage`, `mv.reloadedFor.v1`;
  another tab, still on the old build, reloads for it on its own). If the live build still differs
  after a reload (a shell the network did not replace), the tab does not reload again for that
  build; only a still newer one reloads it again.
- vercel.json sends `Cache-Control: no-cache` for the page, `flutter_bootstrap.js`,
  `main.dart.js`, `flutter_service_worker.js` and /commit.txt (every path outside
  `/assets/`, `/canvaskit/`, `/icons/`, `/zxing/`), so the shell is revalidated, never kept.
- **A file removed from the bundle** is still asked for by an app left open on the last release
  (it reloads soon, but not at once, in a game). `frontend/tool/release_assets.json` lists the files of the
  last release (a fallback; `just record-assets` in `frontend/` writes it and REFUSES while a
  removal is uncovered); `frontend/test/design_system/asset_release_test.dart` compares the bundle with the
  files at the main branch (origin/main) (CI fetches it) and fails when one is gone from the bundle unless it is a retired alias that stays as a copy (`ArtSet.retired`) or is in the file's
  `removedOnPurpose` with a date and a reason.
- **Checks**: "Web page smoke" first runs `frontend/tool/web_smoke/routes.test.cjs`, which compiles
  vercel.json with Vercel's own `@vercel/routing-utils` (installed in that job only, by
  `just web-smoke-setup`) and walks its routes; then `frontend/tool/web_smoke/smoke.cjs` serves the build
  through the same walk: a made-up picture is a 404, `/commit.txt` is the commit built,
  `/app` still redirects, app routes still get the page, an old tab reloads itself for the new
  build when resumed, and a shell that stays old is reloaded for once, never in a loop. After a
  merge, "Deployed Check" also asks the live host for `/commit.txt` (must be the merged commit),
  a made-up picture (must be 404) and the join link of the table it opened, `/join/<code>` (must
  be 200 with the app's page: `/` is a file, so only a route proves the rewrite).

**The installed Android app** has no service worker and its pictures ship inside it: it never
reloads and does not look (`BuildId.mine` is `local` off the web). An old installed app keeps its
own pictures and screens and only talks to a newer server; the server's changes are
deploy-safe for it (`Deploy-safe changes` below), and the owner installs a new file from
`/app` when one is wanted. There is no updater.

## Android app download

Friends get the app from one stable address; nobody builds or hands out a file by hand any more.

* **How it is built:** the workflow `.github/workflows/android-download.yml` ("Android App Download") runs on every push to `main` that touches `frontend/**`
  and on manual dispatch ("Run workflow").
  It runs `frontend/tool/build_android.sh` with `API_ORIGIN=https://midnight-village-anthelion.vercel.app` and
  `PUBLIC_ORIGIN=https://midnight-village-app-anthelion.vercel.app` (Flutter 3.38.10, Java 17, the runner's Android SDK), signed with the public key in
  `frontend/android/release-key/`.
* **Where it goes:** the arm64 APK (nearly every phone since 2017; the script builds one APK per processor, so no universal one) is uploaded as
  `midnight-village.apk` to one rolling GitHub release, tag `android-latest`, replacing the previous file
  (uploaded under a temporary name, retried, then the old asset is deleted and the new one renamed through the REST API, so the release is never without a file; only from `main`; the release notes name the commit it was built from).
  The release is created on the first run, marked not "latest".
* **The address:** `https://github.com/doodla/midnight-village/releases/download/android-latest/midnight-village.apk` (the repository is public).
  The web app's short address `https://midnight-village-app-anthelion.vercel.app/app` redirects there
  (`redirects` in `frontend/vercel.json`, a temporary 307, answered before the single-page rewrite; the app's router has no `/app`).
  The web app's first screen (01) shows a quiet "Get the app" link that opens `/app`, only in an Android browser.
* **First merge:** the link on 01 exists about ten minutes before the first file does (the build has to finish); until then it leads to a not-found page.
* **Not a check:** it never runs on pull requests and is not in `docs/dev/main-ruleset.json`;
  it runs in two jobs: "Build Android APK" (Java, Flutter, Gradle: a read token, not kept on disk) hands the file to
  "Publish Android APK", the one job with `contents: write` (a release asset is repository contents), which runs only `gh`.
  Every action in a job with a write token is pinned by commit, its version beside it (`WriteTokens` in the test below).
  A failed build does not block anything; the previous file stays.
  `.claude/guardrails/tests/test_workflows.py` holds it to those rules.
* **Untested until the first run on `main`:** the workflow itself (it cannot run off GitHub);
  check the Actions tab after the first merge that touches `frontend/`, and that the asset downloads.
  Anyone with an older APK signed with another key uninstalls once (above).

## The check after each merge

Nobody watches deployments by hand. After every merge to `main` the workflow
`.github/workflows/deployed-check.yml` ("Deployed Check") runs `tool/deployed_check.py`
against the two live addresses, from outside, with no account and no secret:

1. **Moves the live branches** (`tool/promote_live.py`, above), then **waits for each side's
   build** (up to 15 minutes): the server's `/api/health/` names the commit its build was made
   from (`commit`, Vercel's `VERCEL_GIT_COMMIT_SHA`) and the app serves `/commit.txt`
   (written by `frontend/tool/vercel_build.sh`). Each is compared with the commit its own
   branch holds. When one does not arrive, the run says which side, goes on to check the
   builds that are serving, and stays red.
2. **Health** answers JSON.
3. **The app and its server**: the page loads, its bundle names the server origin, and the
   server lets the app's origin call it (a CORS preflight).
4. **A real Start and Join**: guest A is made, opens a table, guest B joins by its code, both
   read the table and see two players. Every answer must be JSON with the expected status.
5. **A deal and a restart heard on the socket** (`--sockets`, `tool/deployed_sockets.py`):
   three more guests sit at a table, two listen on the lobby's socket, the host deals, and
   both must hear `game_started` within 5 seconds. The game is played through by requests
   (every length short), the host plays again, and both must hear the table reopen. The log
   says how long each took. The deal and a restart reach the other phones only this way
   (the rescue is a read every 15 seconds while a phone's socket is down; a socket that
   hears no heartbeat frame for 2.5 beats counts as down and is opened again), and nothing
   else opens a socket on the live server.
   **How long it took** (`--timings`, `tool/deployed_timing.py`): every request of this step is timed over a connection kept open,
   and each read is repeated five times and the settings change three.
   The run's summary on GitHub shows a table per kind of request: the caller's time (first, median, worst)
   and the server's own `Server-Timing` header (`total`, and `connect` when it made a database connection),
   then how long after the deal and play again were sent the other guests' sockets had the event.
   The same numbers are kept 30 days as the run's `deployed-timings` file, to compare two merges:
   `python3 tool/deployed_timing.py compare <before.json> <after.json>` sets two runs side by side.
   A report only: no number fails the check (the runner's network is noisy; a budget waits for a week of numbers).
6. **Everyone leaves, always**, also when a step failed or its answer was lost: each guest asks
   the server where it sits and leaves that table; the last one out deletes it. A table in a
   game cannot be left, so after a failed socket step leaving is tried until the game has
   ended by its own short timers (up to 90 seconds).

**What it leaves in the live database**: five guest accounts per run, named `Deploy check A`,
`B` and `C` (no table, no game). The two listeners count in "N at tables" for the seconds
their sockets are open. Nothing prunes the guests yet (to do with the server cleanups: guests
with those names older than a day; why that can wait: "The watch between merges").

**When it fails**: the run "Deployed Check" is red on `main` (the Actions tab; GitHub emails
whoever's merge started the failed run). The log has one line per step, `ok` or `FAIL`
with what answered. A failure means players may be looking at a broken game: read the line,
then go back (below). A newer merge cancels an older run that is still waiting. By hand:
"Run workflow" on `main`, or locally `python3 tool/deployed_check.py --api <server origin> --app <app origin>`.

### Going back

**The way back is forward:** `just revert-release <PR number or commit>` (`tool/revert_release.py`).
It makes a branch from `main` that undoes that merge and prints what happens next: which side
redeploys, whether the change added migrations and what they now need, and that the rollback
floor is not crossed. It pushes only with `--push`. Its pull request merges like any other; the
release job then promotes it (main's checks first, the server before the app). Nobody moves a
live branch back: GitHub refuses it (`docs/dev/rulesets/`) and so does the Bash guard.

- **Migrations stay.** A deploy only migrates forward, so the live database keeps what the
  change added; the revert keeps those migration files, and undoing their schema is a new,
  deploy-safe migration (a column or table in two pushes; "Deploy-safe changes" below).
- **Faster, by the owner only: Vercel's Instant Rollback.** On Hobby it goes back to the
  immediately previous production deployment only. Afterwards Vercel turns off auto-assignment
  of production domains: **later merges build but do not go live** until someone promotes a
  deployment in Vercel (the project's Production tile, Manage, pick one, Confirm; Vercel's docs,
  "Undo a rollback"). While the server is rolled back, the release job refuses to move the app
  ("the server is not serving ..."): that red run is the reminder. Never promote a deployment
  older than the rollback floor (`FLOOR` in `tool/promote_live.py`).
- **Data**: Neon's Free plan restores up to 6 hours back (at most 1 GB of change history), and
  keeps one manual snapshot (owner's console; Neon's plans page, 28 November 2026). Take that snapshot before merging a migration that moves data.

## The watch between merges

Between merges nothing else would notice that the live game broke (Neon suspended at its
monthly limit, Upstash over its commands, Vercel paused, an Instant Rollback). So
`.github/workflows/live-watch.yml` ("Live Watch") runs the same check every 6 hours and by
hand ("Run workflow"), moving nothing: `tool/deployed_check.py --deep --sockets` against what
serves now. `--deep` asks `/api/health/?deep=1` (`backend/apps/core/health.py`): a fresh
database connection runs `SELECT 1` and a fresh Redis client sends one `PING`, each with 5
seconds, and the answer is only `ok` or `failed` per part plus the commit (503 when a part
failed; plain `/api/health/` answers as before). The check after each merge passes `--deep` too.

**Cost on the free plans** (four runs a day): each run keeps Neon awake about 7 minutes (the run, then
5 idle minutes before it sleeps): about 0.1 CU-hours a day at the 0.25 CU minimum, some 4 a
month of the 100; it sends a few hundred Redis commands (an estimate, not measured; of 500,000 a month) and about a hundred requests to Vercel. The check after each merge
already runs the same thing on every merge, several dozen times a day, so the watch adds little.
**What it leaves behind** is the same as that check's: five guest accounts per run (one user
row and one refresh-token row each, about 1 KB), no table and no game (the last one out deletes
the table). At four runs a day that is about 7 MB a year against Neon Free's 1 GB per project, and real
players' guests are kept the same way, so no clean-up was added; pruning old guests is a server
clean-up to do for all guests at once.

**When it is red**: the failed step's line names the part (`database failed`: look at Neon;
`redis failed`: Upstash; no answer: Vercel). It tells nobody but the Actions tab: the owner
does not read GitHub (to do: a push to their phone).

**What it proves that "Web page smoke" does not.** "Web page smoke" builds the page and opens
it in Chrome against no server: it never makes a request through Vercel's own routing. On 22
November 2026 a routing change (#66) passed every check and broke the live app for about
half an hour, because API calls got the app's page back. No check that runs before the merge
can see the deployed routing; this one makes real requests through it, minutes after.

**What it does not prove**: the phone's side of an event (that the screen moves when it is
heard), the game's own socket (`/ws/onuw/...`), timers through the queue (the check moves
every stage on by request), and a night action.

`backend/tests/core/test_deployed_check.py` runs the same script against a local server on
every pull request, so a change to the guest, table, join or leave answers that would break
the check fails before the merge. `backend/tests/core/test_deployed_sockets.py` does the same
for the socket step, against a local server that serves sockets.

## Seeing the live app (observability)

Nobody copies a report by hand: the live app measures itself, and the numbers land where the owner can look.
What Vercel offers was read from its docs on 27 November 2026 (both projects are on Hobby).

- **Speed Insights (Vercel, free on Hobby)**: the browser's own Core Web Vitals from real phones, INP among them
  (tap to the next frame: a lab run on 27 November showed every tap on the CanvasKit canvas counted as an interaction).
  The app loads Vercel's `/_vercel/speed-insights/script.js` after its start, on a build with a commit only
  (`frontend/lib/core/perf/vercel_insights_web.dart`). Where: the app project's **Speed Insights** tab.
  The free tier shows the Real Experience Score (one score from LCP, CLS, INP, FCP) by route, 24 hours and 7 days,
  10,000 events over a rolling 30 days for the whole team (then collection pauses 14 days or more; nothing is billed).
  The INP, LCP and CLS numbers themselves need Speed Insights Plus (Pro only).
  No dashboard toggle is needed for the free tier; `vercel project speed-insights enable` is the paid Plus upgrade.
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
  limited per address, stamped to the hour, cleared after 30 days or beyond the newest 2,000. Every label must be made
  of the closed lists' words (`vocabulary.py`: the app's screens, controls and socket events, and this server's own
  routes with ids as `·`), so a name, a role, a code or an id cannot be kept whatever a phone sends; of the phone only
  "android chrome" and the like, its pixel ratio, cores, memory and renderer (no full browser name, graphics chip or
  screen size).
- **Reading them is the owner's only**: a summary sent mid-game says which screens and controls one phone used, which
  can tell what it did at night, so `GET /api/observe/report/` answers 404 unless the request carries the server's
  `FIELD_REPORT_KEY` (an environment variable, not set today: the report is closed to everyone and the summaries are
  kept). With the key set on the server and on the owner's machine, `FIELD_REPORT_KEY=... just field-report [--last N]
  [--json]` (`tool/field_report.py`) prints the last summaries merged: how many were a game's end, per kind of tap and
  device the median and 90th percentile of each leg, the screens with the most long frames, the slowest screen
  changes, each request split into the server's own time and the time outside it, and cold starts seen in play
  (`boot`: far slower outside the server than the summary's other requests, an instance starting; `db_wake`: the
  database connection was, Neon waking), each with how long the phone had asked nothing before it.
  `backend/tests/core/test_open_routes.py` checks every route: no 5xx for a hostile body, and nothing a caller sends comes back
  to anyone without an account.
- **Not free, so not on** (each needs Pro, $20 a month with $20 of usage included):
  Speed Insights Plus ($10 per project a month plus $0.65 per 10,000 events: the vitals' numbers, Poor entries, 30 days),
  Observability Plus ($1.20 per million events: function latency by route, 30 days of runtime logs),
  drains ($0.50 per GB), Web Analytics custom events ($0.03 per 1,000). On Hobby, Observability keeps 12 hours with no
  latency figures and runtime logs keep 1 hour.

## Deploy-safe changes

The previous code serves while `migrate` runs on every deploy (every deployment of `main` builds and migrates the shared database). Checked by tests and `just check`, not by habit:
- **Migrations are frozen once pushed.** Every push migrates the live database;
  to change the schema again, add a NEW migration, never edit a pushed one.
  `just check` runs `makemigrations --check --dry-run` (a model change without its migration fails the gate and CI).
- **No application code in a migration** (no `from apps...`): copy what it needs, frozen. `backend/tests/test_migration_rules.py` scans every migration file.
- **`SET LOCAL lock_timeout = '5s'` is the first operation** of every migration from 0010 on (same test), so an ALTER that cannot get its lock fails the build
  instead of blocking the live site behind it.
- **Every new NOT NULL column has a `db_default`** (and a Python `default`), because the old code's INSERTs omit it.
  A backfill touches only what it must (finished tables stay blank) and new code treats a blank value as "not backfilled yet"
  (a blank token is filled at the deal).
- **A column is removed in two pushes.** The previous code's model still has the field, so every INSERT it makes names the column:
  drop it in one push and those INSERTs fail from the migration until the new build is promoted (every join, for `LobbyMember`).
  Push 1: take the field out of the model with `SeparateDatabaseAndState` (state only) and give the column a database default, so both builds can write
  (`backend/apps/core/migrations/0011_lobbymember_is_ready_left_to_the_database.py` is the pattern, with its test).
  Push 2, once push 1 is live: drop the column
  (`backend/apps/core/migrations/0012_lobbymember_drop_is_ready.py`, database only, with its test and a frozen INSERT in push 1's shape).
  After push 2 a build from before push 1 can neither read nor write that table
  (its model still selects the column, so every lobby page fails, not only a join):
  roll forward instead. The rollback floor is code: `FLOOR` in `tool/promote_live.py` (today #81, where `is_ready`
  left the model); the release job refuses to put anything older on a live branch.
- **The previous build is run against the new schema, on every pull request with a migration.** `just previous-build-check`
  (`tool/previous_build_check.sh`, a step of GitHub's "Backend Checks") checks out main, puts this change's migrations in it, builds a database from them and
  runs main's own tests on it. A migration the serving build cannot live with fails there
  (dropping `is_ready` in one push fails with "column is_ready does not exist" in every test that seats a player).
  It covers one step back, which is what a deploy does;
  a rollback further back is a decision, not a check.
- **A migration that moves or fills data gains a case in the migration test**
  (that the previous build can still read and write is the previous-build check's job, above; no new frozen INSERT is needed for it).
  `backend/tests/test_migrations.py` (marker `migration`) applies the REAL migrations (the rest of the suite uses `--nomigrations`, where these tests skip), seeds
  old-shape rows through the historical models, migrates forward, asserts, runs the old code's INSERTs (`backend/tests/old_code.py`, never add columns to them), then
  back and forward again. `just test` runs it as a second pass (`just test-migrations`, about 5 s);
  CI runs `just test`.
- **A new socket event type reaches instances that have no handler:** consumers extend `core.consumers.TolerantJsonWebsocketConsumer`, which logs an unknown
  type at WARNING and drops it
  (and raises when `ONUW_STRICT_SOCKET_EVENTS` is true: test, development and harness settings, so a misspelled type in new code still fails the suite).
- **Rolling back past practice players** (code without `backend/apps/core/practice.py`) while practice tables exist:
  the old handover and owner-leaving code does not skip them, so it could hand a table to a practice account (and the old app would show them as people).
  Before such a rollback, close those tables (every `LobbyMember` whose username starts with `practice-`).
