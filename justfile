# Root Justfile for Midnight Village Monorepo
# Run `just` or `just --list` to see available commands

# Use bash with strict error handling
set shell := ["bash", "-uc"]

# Backend justfile delegation helper
backend_just := "just --justfile backend/justfile --working-directory backend"

# Default recipe: show help
default:
    @just --list

# --- Setup ---

# Install backend dependencies
install:
    {{backend_just}} install

# --- Development ---

# Run backend development server
dev:
    {{backend_just}} dev

# Run backend on specific port
serve port="8000":
    {{backend_just}} serve {{port}}

# Run Django management command
manage *args:
    {{backend_just}} manage {{args}}

# --- Database ---

# Run backend migrations
migrate:
    {{backend_just}} migrate

# Create backend migrations
makemigrations *args:
    {{backend_just}} makemigrations {{args}}

# --- Testing ---

# Run backend tests, then the .claude/ guardrail tests. With arguments only those backend
# tests, without the coverage floor: `just test tests/onuw/test_x.py -v`. A helper's whole
# run is a job (tool/jobs.py: it returns at once; `just heavy --ask` answers in pieces).
test *args:
    @{{ if args == "" { "tool/jobs.py front test -- just _test" } else { "just _test " + args } }}

_test *args:
    {{backend_just}} test-backend {{args}}
    @{{ if args == "" { "just test-guardrails" } else { "true" } }}

# Run the .claude/ hook tests: guardrails (Python 3.14 through uv), the workflows' recipes and the commit gate's routing.
# Side by side as the commit gate runs them, without Flutter and Dart as in GitHub's "Backend Checks"
# (which runs this): a test that fails only beside another, or needs them, fails here (tool/guardrail_run.py).
test-guardrails:
    uv run --quiet tool/guardrail_run.py

# When the change has a migration: the previous build's own tests on a database built by
# this change's migrations (the live server migrates while the previous build serves).
# Does nothing without a migration. GitHub runs it in "Backend Checks".
previous-build-check *args:
    @tool/previous_build_check.sh {{args}}

# A pull request that edits a guard test, or adds words a player reads, says so and why
# in its description (tool/guard_edits.py, tool/words_added.py). Locally these only
# remind; on GitHub (PR_BODY set) a missing line fails. Its title is held to the commit rule
# (tool/commit_msg.py). All run even when the first fails.
guard-edits *args:
    #!/usr/bin/env bash
    status=0
    uv run --quiet --no-project tool/commit_msg.py --title || status=$?
    tool/guard_edits.py {{args}} || status=$?
    tool/words_added.py {{args}} || status=$?
    exit "$status"

# Everything that judges a pull request by its title and description: the title (it becomes
# the commit on main), the guard edits and words added above. GitHub's "PR description" check
# runs this, again on every edit of either; the heavy checks do not read them. Locally it only
# reminds.
description-check:
    @just guard-edits

# Give the disk back: a worktree gone quiet (no source change for hours, no process in it)
# loses its build output; one whose branch is merged (its remote is gone) is removed when
# nothing in it is uncommitted. `just tidy --dry-run` says what it would do (tool/tidy.py).
tidy *args:
    @tool/tidy.py --worktrees {{args}}

# Every word a player reads on one page, made from the code: frontend/build/copy.md
# (not committed; the code is the one home of the words). GitHub attaches it to each run.
copy-page *args:
    @tool/copy_page.py {{args}}

# Deliberate mistakes that prove the privacy and live-data tests bite: each is put into a
# throwaway copy of the tree and its named test must fail (tool/prove_guards.py). `just prove-guards <name>`
# runs one, `--list` lists them. GitHub runs them once a week (guards-weekly.yml), never on a
# pull request: run the ones you touched after editing a break or the test it proves.
prove-guards *args:
    @tool/jobs.py front prove-guards -- tool/heavy.py --name prove-guards -- tool/prove_guards.py {{args}}

# Past incidents as pass/fail cases (tool/replay.py, docs/dev/replay.md): each real bug is put back on a
# scratch copy of this tree and only the narrow test that should fire is run. `--list` lists the cases,
# `--without <check>` is the ablation: what only that check catches. A full run is minutes, so a helper's
# shell gets a job (`just heavy --ask <job>`); it waits its turn in the heavy queue like prove-guards.
replay *args:
    @tool/jobs.py front replay -- tool/heavy.py --name replay -- tool/replay.py {{args}}

# The queue every heavy command goes through. (tool/heavy.py: a few at once, the rest wait their
# turn and say where they are. The recipes that are heavy (tests, builds, screens, phone-frames,
# the harness) use it themselves; the long ones run as jobs for a helper (tool/jobs.py).
# `--start <command>` runs any command as a job; `--ask [job]` answers in pieces under 4.5 minutes.
# The command runs in the folder you are in, its quotes kept.
# Usage: just heavy <command...> | --status [job] | --start <command...> | --ask [job] | --again <job> | --cancel <job>
[no-cd]
[positional-arguments]
heavy *args:
    @"{{justfile_directory()}}/tool/heavy.py" "$@"

# The one way to merge to main: one approved change, or up to four joined, checked once and released
# together (tool/release.py). It keeps the turns: nobody cuts off main's checks of the merge before.
# Usage: just release --merge <PR> | just release <PR> <PR> ... and, once that branch is green, --merge
release *args:
    @tool/release.py {{args}}

# The way back from a bad release: a branch from main that undoes one merge, and what happens
# next (which side redeploys, its migrations, the floor). Pushes only with --push; never a live branch.
# Usage: just revert-release <PR number or commit> [<another> ...] [--push]
revert-release *args:
    @tool/revert_release.py {{args}}

# While building: the fast checks and only the tests this change can reach.
# (tool/piece_check.py; `just piece-check --list` prints the plan). GitHub runs everything.
# Cheapest step first; it stops at the first failure. Heavy steps wait their turn in `just heavy`'s queue.
piece-check *args:
    @tool/piece_check.py {{args}}

# LAST, and the only way to hand a piece over. It refuses work
# that is not committed and pushed, then runs what piece-check has not passed on these files:
# the fast checks now (stopping at the first failure), the slow steps once per commit in the
# background, with the screens beside main on contact sheets. The hand-over file fills in and
# says READY only when every step passed on the commit it names (tool/handover.py).
# `--wait` blocks for the slow steps in pieces under 4.5 minutes; `--plan` says what it would run.
handover *args:
    @tool/handover.py {{args}}

# FIRST: everything a piece needs, copied from the sources (tool/brief.py). On a screen:
# its spec section and the owner's words about it (word for word), its states, files, tests, and who else is in them.
# Work that is not a screen has an area brief (the lobby's queue, the outbox, the kit, the
# words, the models, the server: tool/brief_areas.py). Alone, it lists every brief.
# Usage: just brief 09   |   just brief end-board   |   just brief copy   |   just brief
brief *args:
    @tool/brief.py {{args}}

# Every required GitHub check that can run here, on demand (minutes); it ends by naming
# the ones only GitHub runs. Optionally only some of: backend frontend guardrails
gate-full *blocks:
    @tool/jobs.py front gate-full -- .claude/hooks/gate-full.sh {{blocks}}

# The TLA+ model checks (docs/dev/models/README.md): each model's run script in turn, each a
# step of one job for a helper. Needs TLA2TOOLS. Usage: just models [night2 phone/day ...]
models *args:
    @tool/jobs.py front models -- tool/heavy.py --name models -- tool/models.py {{args}}

# Re-record contract_samples/ from the real server (see backend/tests/README.md)
samples:
    {{backend_just}} samples

# Run backend tests with coverage
test-cov:
    {{backend_just}} test-cov

# Run unit tests only
test-unit:
    {{backend_just}} test-unit

# Run integration tests only
test-integration:
    {{backend_just}} test-integration

# Run contract tests only
test-contract:
    {{backend_just}} test-contract

# A whole game on a slowed phone (release web build, Chrome, CPU 4x): every screen, transition and tap, budgets reported; own backend; every slot of the heavy queue. About 4 minutes a game. Exit 0 measured, 3 a step lost (said), 2 not played. The build is the one players get; PHONE_FRAMES_BUILD=js: the JavaScript one. Usage: just phone-frames [--cpu 1|2|4] [--games 1-3] [--moments a,b] [--out f.json] | --list | --openings (opening the app instead: tool/chrome_bench/openings.py)
[positional-arguments]
phone-frames *args:
    tool/jobs.py front phone-frames -- tool/heavy.py --alone --name phone-frames -- tool/phone_frames/run.sh "$@"

# Which graphics programs the deal still has to build as it moves, with and without the moments the table draws ahead (deal_ahead.dart); own backend and web build. Run it when the deal, 02 or 04 is drawn another way, and after a Flutter upgrade. Exit 0 none missing, 1 named, 2 or 3 not played. Usage: just deal-effects [--guest] [--dpr 1] [--out f.json]
[positional-arguments]
deal-effects *args:
    tool/jobs.py front deal-effects -- tool/heavy.py --name deal-effects -- tool/phone_frames/run.sh --deal-effects "$@"

# The speed run (/speed: a recorded game on the real screens, its pictures measured) in this machine's Chrome, on the release build; prints the JSON it copies. Alone in the heavy queue. Exit 0 printed, 3 it stopped or asked another address, 2 not run. Usage: just speed-lab [--renderer wasm|js] [--ratio 0.5] [--pictures <folder>]
[positional-arguments]
speed-lab *args:
    tool/jobs.py front speed-lab -- tool/heavy.py --alone --name speed-lab -- tool/speed_run/lab.sh "$@"

# Remake the speed run's recorded game (frontend/assets/speed_run/ten.json) from a game of ten on a local server
speed-record:
    tool/jobs.py front speed-record -- tool/heavy.py --name speed-record -- uv run --quiet tool/speed_run/record.py

# One bot game filmed at the owner's phone width (411), the branch (default HEAD) merged with main beside main's own film (made once per main commit, kept): strips side by side, READ-ME-FIRST.md (what differs, changed pages first), rules.md (what the play-tester judges by) and changed.json, in frontend/build/play-through/<branch>/; one slot of the heavy queue. Exit 0 filmed or nothing a player sees changed, 3 a moment lost (named), 2 not played or the merge has conflicts. Usage: just play-through [<branch>] [--always] [--table four] [--moments a,b] [--slow-at a,b] [--intent <file or words>]
[positional-arguments]
play-through *args:
    tool/jobs.py front play-through -- tool/heavy.py --name play-through -- tool/phone_frames/play_through.py "$@"

# The play-tester's exam (issue #236; tool/play_exam.py): prepare plays eleven folders (about an hour), refresh rebuilds them unplayed, score judges the saved reports per model, a reader's read outside its folder voiding its report. Usage: just play-exam prepare|refresh --key-dir <dir> [--out <dir>] | just play-exam score <reports> --key-dir <dir> --transcripts <dir>
[positional-arguments]
play-exam *args:
    uv run --quiet tool/play_exam.py "$@"

# Is a change faster or slower on a phone? <base> against <head> (default: this tree), alternated, N runs a side, one command holding every slot of the heavy queue: per moment better / level / worse with each side's median and range, a sentence for the owner, verdict.json beside it. Exit 0 when measured, whatever the verdict. It holds the whole machine about 34 min (no other heavy job runs): run it when nothing else does, never as a routine step. Usage: just speed-verdict origin/main [<head>] [--moments a,b] [--runs N] | just speed-verdict --list
[positional-arguments]
speed-verdict *args:
    @tool/jobs.py front speed-verdict -- uv run --quiet tool/phone_frames/speed_verdict.py "$@"

# On the real game in Chrome, CPU 1x and 4x, idle and busy: quick touches tap, held ones hold, on every part with a hold (tool/tap_hold/parts.py); own backend. Usage: just tap-hold [part,...] [--touches n]; TAP_HOLD_BREAK=1 builds the break
tap-hold *args:
    tool/jobs.py front tap-hold -- tool/heavy.py -- tool/tap_hold/run.sh {{args}}

# The live server's round trips and socket events, with three throwaway guests at one throwaway table (read-mostly, no load)
phone-frames-live *args:
    uv run --quiet tool/phone_frames/live_rtt.py {{args}}

# What real phones measured in real play (the live app's summaries: one at each game's end, one of the play before a hidden tab): per kind of tap the median and 90th percentile of each leg by device, slowest screens, cold starts. The owner's only: needs FIELD_REPORT_KEY (the server's same key). Usage: FIELD_REPORT_KEY=... just field-report [--last N] [--commit HEX] [--renderer skwasm|canvaskit|unknown] [--groups N] [--evenings N] [--json] [--api origin]
field-report *args:
    uv run --quiet tool/field_report.py {{args}}

# The week's numbers for the owner's board, read from GitHub (REST, about 2 minutes): hours from opened to merged, rounds of fixes, false alarms, check minutes per merged pull request. Usage: just week-numbers [--end YYYY-MM-DD] [--json]
week-numbers *args:
    uv run --quiet tool/week_numbers.py {{args}}

# Boot the harness backend, then run the end-to-end harness (API + UI runners)
# against it and tear it down (needs Postgres; see docs/dev/debug-harness/)
test-harness:
    {{frontend_just}} test-harness

# Tap to guest screen on a slowed phone (deal, play again) against a budget; own backend, web build, Chrome. About 5 minutes. Usage: just phone-timing [rounds]
phone-timing *args:
    tool/jobs.py front phone-timing -- tool/heavy.py -- tool/phone_timing/run.sh {{args}}

# --- Code Quality ---

# Run backend linting
lint:
    {{backend_just}} lint

# Run backend linting with auto-fix
lint-fix:
    {{backend_just}} lint-fix

# Format backend code
format:
    {{backend_just}} format

# Check backend formatting
format-check:
    {{backend_just}} format-check

# Run backend type checking
typecheck:
    {{backend_just}} typecheck

# Every fast check GitHub's Backend Checks runs first. The backend's quality checks, the instruction files' paths and recipes,
# that no source file has grown past what can be read whole (tool/check_file_sizes.py),
# that nothing names a Python tool uv, ruff and ty replaced (tool/astral_only.py),
# that no line of the notes is so long that two branches clash on it (tool/doc_lines.py),
# that what each agent must read stays within its limit (tool/context_budget.py),
# and that the facts the notes state about the code are what the code says (tool/gen_docs.py)
check:
    {{backend_just}} check-backend
    {{backend_just}} lint-tools
    tool/copy_page.py --check-spec
    tool/check_instruction_links.sh
    tool/check_file_sizes.py
    tool/astral_only.py
    tool/doc_lines.py
    tool/root_recipes.py
    tool/context_budget.py
    tool/gen_docs.py

# Fix all auto-fixable issues
fix:
    {{backend_just}} fix

# --- Utilities ---

# Show backend dependencies tree
deps:
    {{backend_just}} deps

# Shell into Django environment
shell:
    {{backend_just}} shell

# Clean up cache files
clean:
    {{backend_just}} clean

# --- Frontend ---

# Frontend justfile delegation helper
frontend_just := "just --justfile frontend/justfile --working-directory frontend"

# Run Flutter app (web)
flutter-run:
    {{frontend_just}} run

# Run Flutter code generation
flutter-build-runner:
    {{frontend_just}} gen

# Run Flutter code generation (watch mode)
flutter-watch:
    {{frontend_just}} watch

# Run Flutter tests
flutter-test:
    {{frontend_just}} flutter-test

# Analyze Flutter code
flutter-analyze:
    {{frontend_just}} analyze

# Render every app screen to PNG next to its mock (see frontend/test/README.md)
screens *args:
    {{frontend_just}} screens {{args}}

# The nightfall and the dawn in motion: frames and a strip of each (frontend/test/README.md)
scene-frames *args:
    {{frontend_just}} scene-frames {{args}}

# The night board's pick and clock in motion: a frame per 17 ms (frontend/test/README.md)
night-frames *args:
    {{frontend_just}} night-frames {{args}}

# The cold-read pack of first-game journeys (the journeys: frontend/test/helpers/sheet/pack_journeys.dart)
playtest-pack *args:
    {{frontend_just}} playtest-pack {{args}}

# Run Flutter integration tests on Chrome
# Uses flutter drive because flutter test does not support web devices
flutter-test-integration:
    {{frontend_just}} flutter-test-integration

# Run Flutter integration tests in headless mode (CI)
flutter-test-integration-ci:
    {{frontend_just}} test-integration-ci

# --- Every recipe from the root ---
#
# A recipe that lives in frontend/ or backend/ runs from here too, under the same name
# (guardrails/tests/test_recipes_everywhere.py holds this list complete). Run from inside
# frontend/ or backend/, a root recipe is found as well (`set fallback` there).

# (frontend) Analyze code; fails on any issue (errors, warnings and infos alike)
analyze *args:
    {{frontend_just}} analyze {{args}}

# (frontend) Usage: just app-icon [preview-dir]   (a folder: also each candidate's layers)
app-icon *args:
    {{frontend_just}} app-icon {{args}}

# (frontend) Needs API_ORIGIN and PUBLIC_ORIGIN in the environment: stops, saying so, without them.
build-android *args:
    {{frontend_just}} build-android {{args}}

# (frontend) Build for iOS (production)
build-ios *args:
    {{frontend_just}} build-ios {{args}}

# (frontend) Build for web (production)
build-web *args:
    {{frontend_just}} build-web {{args}}

# (frontend) PROVENANCE.md there). Deterministic. Run `just skin-art` after. Needs uv.
card-back-art *args:
    {{frontend_just}} card-back-art {{args}}

# (frontend) Usage: just card-frames [folder] [label]
card-frames *args:
    {{frontend_just}} card-frames {{args}}

# (frontend) A web build with no --dart-define must not contain the /debug toolbar
check-release *args:
    {{frontend_just}} check-release {{args}}

# (frontend) view this instead of opening screens one by one. Usage: just contact-sheet [folder] [out.png]
contact-sheet *args:
    {{frontend_just}} contact-sheet {{args}}

# (frontend) Usage: just end-night-frames [folder] [width]
end-night-frames *args:
    {{frontend_just}} end-night-frames {{args}}

# (frontend) into <folder>. Usage: just end-pictures [folder]
end-pictures *args:
    {{frontend_just}} end-pictures {{args}}

# (frontend) Usage: just end-reveal-frames [folder] [width]
end-reveal-frames *args:
    {{frontend_just}} end-reveal-frames {{args}}

# (frontend) Run golden tests and generate diff report if any fail
flutter-golden-check *args:
    {{frontend_just}} flutter-golden-check {{args}}

# (frontend) Generate visual diff report from golden test failures
flutter-golden-report *args:
    {{frontend_just}} flutter-golden-report {{args}}

# (frontend) Update the golden baselines in test/design_system/goldens/ (Linux only)
flutter-golden-update *args:
    {{frontend_just}} flutter-golden-update {{args}}

# (frontend) Run golden tests only (tagged 'golden'; Linux only, skipped on other OSes)
flutter-test-golden *args:
    {{frontend_just}} flutter-test-golden {{args}}

# (frontend) Run code generation
gen *args:
    {{frontend_just}} gen {{args}}

# (frontend) (about 50 s: GitHub runs it, and `just gate-full`; the commit gate does not)
gen-check *args:
    {{frontend_just}} gen-check {{args}}

# (frontend) Usage: just loading-clips [folder]
loading-clips *args:
    {{frontend_just}} loading-clips {{args}}

# (frontend) contact sheet. Usage: just look <state> [width] [height]   (default 412 915)
look *args:
    {{frontend_just}} look {{args}}

# (frontend) Usage: just paper-components [folder]
paper-components *args:
    {{frontend_just}} paper-components {{args}}

# (frontend) 390) into <folder>. Usage: just paper-dress [folder]
paper-dress *args:
    {{frontend_just}} paper-dress {{args}}

# (frontend) Usage: just paper-parts [folder]
paper-parts *args:
    {{frontend_just}} paper-parts {{args}}

# (frontend) test/design_system/asset_release_test.dart holds the bundle to this list.
record-assets *args:
    {{frontend_just}} record-assets {{args}}

# (frontend) Run app on Chrome
run *args:
    {{frontend_just}} run {{args}}

# (frontend) Run app on specific device
run-device *args:
    {{frontend_just}} run-device {{args}}

# (frontend) (resized). Deterministic. Needs uv.
skin-art *args:
    {{frontend_just}} skin-art {{args}}

# (frontend) <folder>. Usage: just story-pictures [folder]
story-pictures *args:
    {{frontend_just}} story-pictures {{args}}

# (frontend) the host's phone, into <folder>. Usage: just talk-pictures [folder]
talk-pictures *args:
    {{frontend_just}} talk-pictures {{args}}

# (frontend) Run integration tests in headless mode for CI
test-integration-ci *args:
    {{frontend_just}} test-integration-ci {{args}}

# (frontend) the second of five parts: GitHub runs the five side by side.
test-widgets *args:
    {{frontend_just}} test-widgets {{args}}

# (frontend) <folder>/<label>/vote. Usage: just vote-frames [folder] [label] [width]
vote-frames *args:
    {{frontend_just}} vote-frames {{args}}

# (frontend) the vote at several table sizes) into <folder>. Usage: just vote-pictures [folder] [width]
vote-pictures *args:
    {{frontend_just}} vote-pictures {{args}}

# (frontend) Run code generation (watch mode)
watch *args:
    {{frontend_just}} watch {{args}}

# (frontend) The Vercel build, then the built page in Chromium as Vercel serves it (tool/web_smoke/). About 10 minutes; given a build, about 3.
web-smoke *args:
    {{frontend_just}} web-smoke {{args}}

# (frontend) Installs what `web-smoke` needs where it looks first (CI: the "Web page smoke" job)
web-smoke-setup *args:
    {{frontend_just}} web-smoke-setup {{args}}

# (backend) Collect static files
collectstatic *args:
    {{backend_just}} collectstatic {{args}}

# (backend) Database shell
dbshell *args:
    {{backend_just}} dbshell {{args}}

# (backend) GET /api/health/ -> 200 before running tests against it.
harness-serve *args:
    {{backend_just}} harness-serve {{args}}

# (backend) (a bare except, `except: pass`, a blind `except Exception`). A tool that fails says so.
lint-tools *args:
    {{backend_just}} lint-tools {{args}}

# (backend) Fail if a model change has no migration
migrations-check *args:
    {{backend_just}} migrations-check {{args}}

# (backend) Create Django superuser
superuser *args:
    {{backend_just}} superuser {{args}}

# (backend) (`just piece-check` at the root uses it)
test-fast *args:
    {{backend_just}} test-fast {{args}}

# (backend) Run tests for specific marker (unit, integration, contract) - no coverage
test-marker *args:
    {{backend_just}} test-marker {{args}}

# (backend) The migration tests, against a database built by the real migrations (no coverage)
test-migrations *args:
    {{backend_just}} test-migrations {{args}}

# (frontend) Usage: just end-link-pictures [folder]
end-link-pictures *args:
    {{frontend_just}} end-link-pictures {{args}}

# (backend) What each request of a game costs the server at 3, 6 and 10 seats (`sql`: the queries)
server-timing *args:
    {{backend_just}} server-timing {{args}}

# (backend) Re-record tests/perf/tap_budget.json after a change that adds or removes a query
tap-budget *args:
    {{backend_just}} tap-budget {{args}}

# (frontend) Clean build artifacts
flutter-clean *args:
    {{frontend_just}} flutter-clean {{args}}

# (frontend) Get dependencies
flutter-deps *args:
    {{frontend_just}} flutter-deps {{args}}

# (frontend) Format code
flutter-format *args:
    {{frontend_just}} flutter-format {{args}}

# (frontend) Check formatting (--output=none: report only, never rewrite files)
flutter-format-check *args:
    {{frontend_just}} flutter-format-check {{args}}

# (frontend) Run tests with coverage (excludes the live-backend e2e harness)
flutter-test-cov *args:
    {{frontend_just}} flutter-test-cov {{args}}

# (backend) The backend's own four checks (lint, format, types, migrations): the first step of `just check`.
check-backend *args:
    {{backend_just}} check-backend {{args}}

# (backend) The backend's tests; with arguments only those, without the coverage floor.
test-backend *args:
    {{backend_just}} test-backend {{args}}

# (frontend) Usage: just flutter-test-times [top]
flutter-test-times *args:
    {{frontend_just}} flutter-test-times {{args}}

# (frontend) GitHub's "Android build" runs it on every pull request. Same addresses as build-android.
android-check *args:
    {{frontend_just}} android-check {{args}}

# (backend) The viewers' two-deal games (marker `privacy_wide`), on every core, no coverage
test-privacy-wide *args:
    {{backend_just}} test-privacy-wide {{args}}

# (frontend) picture. Deterministic. Run `just skin-art` after. Needs uv.
village-art *args:
    {{frontend_just}} village-art {{args}}
