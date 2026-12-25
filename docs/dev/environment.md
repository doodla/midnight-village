# Development environment

What a checkout needs before `just check` and `just test` pass.

## A fresh cloud container: one command

```bash
tool/bootstrap_container.sh
```

It installs the tools below, starts Postgres and runs `tool/setup_env.sh` (about three minutes; safe to run again). The
cloud environment's own setup script does not set up this repository.

## Tools (what the command installs)

- `just`: `uv tool install rust-just`.
- Flutter: `tool/flutter_shim.sh`.
- Postgres 16 with user and password `postgres`/`postgres`. After a container restart it is down: the
  session-start hook starts it, or `service postgresql start`.
- `java` only to run the TLA+ models (`docs/dev/models/`; TLC is not in the repository).

## Each checkout or worktree

```bash
tool/setup_env.sh <db_name>
```

It starts Postgres, writes `backend/.env` with that `DB_NAME`, turns on the commit gate and installs both sides'
dependencies.

- **A worktree needs no setup to check and test**: the recipes write a missing `backend/.env` themselves
  (`tool/ensure_env.sh`, named after the folder). `setup_env.sh` is for choosing the name and installing up front.
- **Quiet worktrees lose their build output** at the next session start: no source change for three hours and no process
  in it. `just tidy` also removes a worktree whose pull request has merged, when nothing in it is uncommitted
  (`just tidy --dry-run` to see first).
- **Every test run has its own database** (`backend/config/test_database.py`), so runs side by side never share one.
  `DB_NAME` itself is only the development database (`just dev`, `just migrate`): give a worktree its own when its
  migrations differ.
- **`DJANGO_SETTINGS_MODULE` never goes in `backend/.env`**: it makes the tests run under the development settings.
- **Harness runs go side by side**: `just test-harness` and `just harness-serve` each take `HARNESS_PORT`, or a free port
  they pick. They share the database `midnight_village_harness`; one migrates it at a time.
- **Timer tests are not timing-dependent**: they wait for the timer itself to finish
  (`backend/tests/timer_threads.py`). A failure under load is a real failure.

## The web integration test in the cloud container

`just test-integration-ci` needs a chromedriver of Chrome's own version on port 4444. The container's may not
match its Chrome: download the matching one from Chrome for Testing
(`https://storage.googleapis.com/chrome-for-testing-public/<chrome version>/linux64/chromedriver-linux64.zip`),
start `chromedriver --port=4444`, then `CHROME_EXECUTABLE=<that chrome> just test-integration-ci`.
If a session is refused running a downloaded binary, it does not work around that.
