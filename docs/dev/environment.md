# Development environment

What a checkout needs before `just check` and `just test` pass.

## A fresh cloud container: one command

```bash
tool/bootstrap_container.sh
```

It installs the tools below, starts Postgres, sets its password and runs `tool/setup_env.sh`
(about three minutes; safe to run again). Without it a fresh container cannot build or test
the app, and the commit gate refuses any commit that needs the frontend checks. The cloud
environment's setup script does not set up this repository. At every session start
`.claude/hooks/session-start.sh` starts Postgres if it is installed and down.

## Tools (what the command installs)

- `just`: `uv tool install rust-just`.
- Flutter, the exact version pinned in `frontend/pubspec.yaml` (`environment: flutter`, read by
  CI, the Vercel build and this command through `frontend/tool/flutter_pin.sh`), unpacked to
  `/opt/flutter-sdks/<version>` by `tool/flutter_sdk.sh`; `/opt/flutter` links to it.
  `flutter` and `dart` in `/usr/local/bin` are a copy of `tool/flutter_shim.sh` (in
  `/usr/local/lib/midnight-village/`, so no checkout can take them away): each runs the version
  the nearest pubspec pins, so a worktree on another pin needs no PATH of its own; one not
  installed yet stops with the command that installs it (`tool/flutter_sdk.sh <version>`).
  A tool that needs the SDK's folder asks `tool/flutter_root.sh`, never the path of `flutter`.
  A hand-over whose change moves the pin draws main with main's Flutter the same way.
- Postgres 16 with user and password `postgres`/`postgres` (the image has Postgres; the
  password is set by the command). After a container restart it is down: the session-start
  hook starts it, or `service postgresql start`.
- `java` only to run the TLA+ models (`docs/dev/models/`; TLC is not in the repository).

## Each checkout or worktree

```bash
tool/setup_env.sh <db_name>
```

It starts Postgres, writes `backend/.env` from `backend/.env.example` (or fixes the existing
one) with that `DB_NAME` and without `DJANGO_SETTINGS_MODULE`, turns on the commit gate
(`.claude/hooks/session-start.sh`: `core.hooksPath` = `.claude/hooks/git`, shared by every
worktree of the clone; the same script runs at the start of every Claude session), then runs
`just install` in `backend/` and `flutter pub get` in `frontend/`.

- **A worktree needs no setup to check and test**: `just check` uses the tools in `uv.lock`
  (`uv run --group lint`), and the recipes that use the database write a missing
  `backend/.env` themselves (`tool/ensure_env.sh`, named after the folder). `setup_env.sh` is
  for choosing the name and installing everything up front.
- **Quiet worktrees lose their build output**: one with no source change for three hours
  and no process in it is cleared at the next session start (the files are made again by the
  recipes). `just tidy` also removes a worktree whose pull request has merged, when nothing in
  it is uncommitted (`just tidy --dry-run` to see first).
- **Every test run has its own database**: pytest builds `test_<DB_NAME>_<process id>`
  (`backend/config/test_database.py`), so two runs side by side, in one checkout or in two,
  never share one (on one machine: the process id is what tells them apart). A run that was killed leaves its database behind; the next run drops it.
  `DB_NAME` itself is only the development database (`just dev`, `just migrate`): give a
  worktree its own when its migrations differ.
- **`DJANGO_SETTINGS_MODULE` never goes in `backend/.env`**: it makes the tests run under the
  development settings.
- **Harness runs go side by side**: `just test-harness` and `just harness-serve` each take
  `HARNESS_PORT`, or a free port they pick (harness-serve prints it), and the test-harness run
  stops only the backend it started (its own process group, a hard kill after 5 s). They share
  the database `midnight_village_harness`; one migrates it at a time.
- **Timer tests are not timing-dependent**: they wait for the timer itself to finish
  (`backend/tests/timer_threads.py`). A failure under load is a real failure.

## The web integration test in the cloud container

`just test-integration-ci` drives `frontend/integration_test/auth_flow_test.dart` in headless
Chrome through `flutter drive`, which needs a chromedriver of Chrome's own version on port 4444
(CI installs both, `.github/workflows/flutter-tests.yml`). The container's chromedriver may not
match its Chrome: download the matching one from Chrome for Testing
(`https://storage.googleapis.com/chrome-for-testing-public/<chrome version>/linux64/chromedriver-linux64.zip`),
start `chromedriver --port=4444`, then `CHROME_EXECUTABLE=<that chrome> just test-integration-ci`.
If a session is refused running a downloaded binary, it does not work around that.
