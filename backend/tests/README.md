# Backend tests

`just test` runs pytest (built from the models, `--nomigrations`) and then the migration tests
in a second pass (`just test-migrations`). `just test tests/path/test_x.py` runs one file (first
pass only). What each suite plays is in its module's docstring.

- **Tiers**: a run that names nothing (`just test`, `just test-fast`) leaves out the tests of a
  tier marker (`backend/tests/tiers.py`); naming a file, a test, `-k` or `-m` runs them. Today one:
  `privacy_wide`, the viewers' two-deal games (`just test-privacy-wide`, a few minutes).
  GitHub runs it as its own job that "Backend Checks" needs, `just gate-full` runs it, and
  `just piece-check` does when a change can reach what a seat is told.
  `backend/tests/test_left_out_runs_on_github.py` (a guard) fails if a test a plain run leaves out is
  run by no required GitHub check.

- **Scanning the repo**: a test or check that reads the repo's files takes them from
  `tool/repo_files.py` (`checkout_files`), never a folder walk, so a worktree copy under
  `.claude/worktrees/` is never read.
- **A game to test**: `seat_game(roles, center, phase=...)` (`backend/tests/onuw/seating.py`)
  seats a table straight into a game; `make_night` drives one through the real services. A test
  builds a `Game` by hand only where the builder cannot fit (one user at two tables, many games
  on one lobby, a game with no seats).
- **Order and time**: pytest-randomly shuffles the tests; every run ends with the line
  `shuffled: replay with --randomly-seed=N` (`says_failures.py`, since `-q` hides
  pytest-randomly's own), and a failure that depends on the order replays with it
  (`-p no:randomly` turns the shuffle off).
  `random` is reseeded from that seed before every test, and a deal started with no seed draws
  from it (`backend/tests/seeded_deals.py`). pytest-timeout stops a test that hangs and prints
  every thread's stack (`timeout` in `pyproject.toml`). A query cut off by it keeps running
  on the database until it ends; a run's own database is dropped by the next run.
  A forked process gets a fresh asgiref executor (`backend/tests/forks.py`); no test leaves a
  connection open on its thread (`backend/tests/shared_thread.py`).

## Side effects after commit, and timers

Socket sends and `timers.schedule` / `cancel` go through `transaction.on_commit`. A test that
calls them inside pytest's transaction uses `django_capture_on_commit_callbacks(execute=True)`
(or `django_db(transaction=True)`).

- An autouse fixture makes `timers.schedule` a no-op; `make_night`
  (`backend/tests/onuw/conftest.py`) records `(key, delay, callback)`, and calling the callback
  runs the job.
- Real rows and threads need `@pytest.mark.uses_timers`; for the queue backend,
  `timers.set_queue_sender(fake)` and `queue_worker.handle_message(payload)`.
- A test with real threads waits on the thread itself (`backend/tests/timer_threads.py`:
  `settle(key)`, `join(thread)`), never a sleep and never the job's side effect (the job runs
  inside the transaction that claims the row).
- A timer the test must cancel or replace first is scheduled far off (an hour).
- Two acts at the same moment run on two threads with a connection each: in one connection a
  missing row lock never shows. `backend/tests/own_connection.py` ends such a thread, also one that
  hangs with a row locked (else the tests after it hang too).
  `backend/tests/onuw/test_host_and_timer_at_once.py` lets the first go on when Postgres shows the
  second waiting for it (`pg_blocking_pids`), or past it.
- `backend/tests/onuw/test_lock_order.py` has every `select_for_update` hold a row and fails
  on two transactions that lock in opposite order (its limits: `lock_order.py`).

## What a tap costs, and what a seat is told

- `backend/tests/perf/test_tap_query_budget.py`: nothing costs more at ten seats than at three,
  and at ten each kind of request costs exactly what `tap_budget.json` says (never over 40 round
  trips). A change that adds or removes a query fails until `just tap-budget` re-records it:
  review its diff as you would a sample's. With a player gone past the grace period (the hand
  tagged `(one gone)`) a read or a beat costs exactly what it costs with everyone here. `just server-timing` prints the table.
- `backend/tests/perf/test_header_hides_play.py`: the live `Server-Timing` header does not vary
  with what the caller cannot see, nor does `Server-Now` with how long the work took.
- `backend/tests/privacy/test_two_deals.py` (a guard): two seeded games differing only in what
  the viewer (seat 1) must not know tell it the same bytes; its cases are main's, kept as they
  were. `backend/tests/privacy/test_two_deals_viewers.py` (a guard) adds to it: the viewers are
  the host and seat 1, each holding every role (and, in one case each, at three seats; in one
  more, a seat past them at ten seats); their cases (`backend/tests/privacy/cases.py`, made from the role registry) change every place
  each may not know, whether each card lies in the centre, each kind of werewolf-for-villager
  swap (seat with seat, seat with centre, centre with centre) and a vote onto the viewer; every
  route and socket frame reaches a viewer or is listed with its reason, and each refusal the
  game makes is asked at every stage (at night, malformed centre picks too). A case that plays the same two games as one of
  `test_two_deals.py` is played there only. What a seat may rightly learn:
  `backend/tests/privacy/plan.py`. A no-leak test asks `seen_by(seat)`
  (`backend/tests/privacy/two_deals_viewers.py`) for both games' every byte, never a word scan.
  The leaks they must catch are recorded breaks (`tool/breaks_leaks.py`, `just prove-guards`).
- `backend/tests/privacy/test_main_privacy_tests_run.py` (a guard): every privacy test main ran
  (`main_privacy_tests.txt`, node ids) is still collected and not skipped. A wider test replaces
  one only with proof that it catches what the old one caught (issue #317), and takes its line off.
- `backend/tests/core/test_channel_layer.py` runs against a real Redis (`REDIS_TEST_URL`, else a
  `redis-server` from PATH, else skipped; on CI it fails instead). One test there waits 6 s: a
  connection quiet for longer than the listener's wait. A slow or silent Redis is `_Line`, a relay in
  front of the real one.
- `backend/tests/onuw/test_a_stopped_server_ends.py` starts and stops a real server (Daphne), in about 4 s.

## Migration tests

`backend/tests/test_migrations.py` (marker `migration`) applies the real migrations, seeds
old-shape rows through the historical models, migrates forward and back, and runs the old
code's INSERTs (`backend/tests/old_code.py`, never add columns to them). Add a case per
migration that moves or fills data. The rules: `docs/dev/deploy-vercel.md`, "Deploy-safe changes".

## Contract samples (`backend/tests/contract`)

`scenarios.py` (and the other `*_scenarios.py`, played after it so nothing earlier moves)
plays real tables through the real API (`recorder.Table`: frozen clock, fixed ids, codes and
seeds) and records what the server sends. `test_contract_samples.py` fails, with
a diff, when the committed `contract_samples/` differ; `just samples` writes them.

- A new endpoint, event or situation is a `table.record(...)` / `table.record_event(...)` line,
  then `just samples`.
- A diff in any sample is a behaviour change: review it, and fix the server if it was not meant.
- `test_contract_privacy.py` fails if any per-player night event is recorded, a game broadcast
  before the results names a role, or the event types a window sends differ between seats.
- `test_sample_coverage.py` takes its cases from the engine's role table, so a new role fails
  until a scenario records it.
