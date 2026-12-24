# The improvement loop

One round: a fresh agent reads this page, makes one improvement, proves it, writes its line
in the log, stops. The next round knows only what is in the repository. Trial: 5 rounds.

## The round

1. Read the log below and `git log --oneline -15`. Do not redo or undo a round without new evidence.
2. Pick the ONE change that most reduces what it costs to improve the game: minutes on a pull
   request, reading before a first edit, steps before a merge, machinery that guards machinery.
   Start from the candidates; a better one you can measure wins. Removing beats rewriting;
   rewriting beats adding.
3. Measure before. Make the change whole: the code, its tests, its recipes, its workflow steps and
   every document that names it. No stubs, no "removed" notes.
4. Prove it: run the tests it touches and `just check`. GitHub runs the rest.
5. Measure after. Add your log line, correct the candidates, commit on the current branch.
   Do not push, open a pull request or merge: the lead does, after a separate review.

## What may change

Everything in the repository, this page and every instruction in it included, except:

- the game's rules (`docs/specs/onuw/index.md`) and what the server does with them;
- what tests hold about hidden information, votes, roles, night order and live data: a test may
  be replaced by a stronger one, never weakened;
- a check is never removed or loosened because it is red. It goes when it catches no real bug:
  show it with `just replay --without <check>`, or say why replay cannot tell and what you read;
- nothing here writes to the live database or its hosts, or moves `live-server` / `live-app`;
- a change players can see is not merged by the loop: it waits for the owner with pictures.

An instruction stays only if someone would do the work differently without it. Cut what repeats
another page, tells history, describes what the code already says, or enforces a wording.
The checks GitHub requires are in its settings, not in `docs/dev/main-ruleset.json`:
`gh api repos/doodla/midnight-village/rules/branches/main`. Never remove or rename a job listed there.

## Candidates

- The pull-request description rules (#418). The live settings do not require that check.
- Instructions still long: `docs/dev/deploy-vercel.md` (272 lines; its report on measuring the live app belongs in
  `backend/apps/observe/README.md`), and `docs/dev/status.md`, whose "(unchecked)" lines date from 28 November.
- `just brief <screen>` takes two minutes the first time, then 2 s (#446); `just brief server` takes 2 s.
- The strict screens step of piece-check (about 210 s, and 75 s more to walk the states after each change to the app):
  GitHub requires both widths. Not measured against what it catches here.
- A sweep that is edited still runs here: `settled_test.dart` alone is 14 minutes, `talk_deck_whole_test.dart` 12.
- piece-check prices an edited sweep like any test file, at seconds.
- In piece-check, a changed `frontend/lib/` file beside a changed sample drops the tests that only read samples.
- No workflow and no piece-check step runs an edited `frontend/test_screens/*_test.dart` but the `screens_*` and gallery
  ones. `paper_dress_test.dart` is the only test that sees `lantern_pool.dart`, and only `just paper-dress` runs it.
- A pass piece-check keeps does not count ignored files (`backend/.env`) or the Flutter and uv versions; the commit gate's does.
- Widget Tests, still the longest wait: every part loads all 245 test files, about five of its 23 to 30 minutes of
  file time. Whole files per part would save that, but only with `settled_test.dart` (15 minutes) and
  `talk_deck_whole_test.dart` (12) cut up first: on paper 405 s for the longest of five parts, against 456 s now.
- Some app code has no brief (`frontend/lib/core/update`, `frontend/lib/core/storage`, `main.dart`: 47 of 358 files): an "app" area would quote its rules.
- `tool/tool_imports.py` misses a tool kept on `self`, in a dict or read by `getattr`, and flags a name a function puts on a loaded tool.
- `just prove-guards --list`, which runs nothing, waits for a slot in the heavy queue (minutes when it is busy).
- Guardrail tests that hold a wording or a tool nobody uses.
- `just replay`: b01, b10 and b14 are broken, their fixes no longer reverse on today's screens (12 of 15 bugs still replay).

## Log

Start, 23 December 2026 (lines): `tool/` 30,043; `.claude/` 25,997; `docs/dev/` 5,555; workflows 1,328.
Main's last green run: Backend tests job 8.8 min, Analyze and Format 9.9, Widget Tests 12.4 (longest part).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | Recorded breaks off pull requests, only the 55 of secrets and live data kept, once a week (#419) | A pull request's run spent 149 s (Backend Checks) and 376 s (Analyze and Format) on them, mean of the 60 newest green runs; `tool/` 30,043 lines, `.claude/` 25,997 | 0 s and 0 s; `tool/` 26,490, `.claude/` 25,140; one weekly run of 9.7 minutes on a 16 GB machine, all 55 caught | 18 red "guards bite" steps on record, none a bug in the game. The wait on a pull request does not shrink: Widget Tests is longer than both. |
| 2 | Widget Tests in five parts, a test file per core; the tests that leaned on an earlier test of their file now stand alone | Longest of three parts: 12.3 minutes a job, mean of the 25 newest green runs; part 1 here 706 s at two files at once | Longest of five parts: 9.4 minutes on its first GitHub run (389 to 566 s); here, 4 cores, 353 to 456 s; 10,107 tests, all green | flutter cuts inside each file. So the check that no phone asks the server for more (`requests_per_game_test.dart`) had never run on GitHub, and two others saw only their part's screens. |
| 3 | The hand-over keeps what piece-check passed on the same files and runs only that plan and the pictures; far tests, lib scans, golden tests, the harness for every app or server change, and the second width are left to GitHub (#448) | One six-file change to the end board, here (4 cores): piece-check 12.5 minutes, then hand-over 34.7. Planned slow steps of the last 60 merged changes: mean 967 s, 2,102 s for the 23 that touch the app | Hand-over 3.2 minutes, all of it the pictures; the same 60: 0 s but the pictures when nothing changed since piece-check; `tool/` 370 lines fewer, `.claude/` 404 fewer | Every step that went is run whole by a check the live settings require. A far test's failure is now heard on the pull request, not in the hand-over file. |
| 4 | Of the app's tests, piece-check runs the edited ones, each changed file's nearest and the one of its own name, a test file per core; the sweeps over screens and phones, and the whole suite after an asset or package change, are left to GitHub. The plan names those sweeps and the changed files no app test here sees | The test step for the files of #399, run here alone: 134 test files, 1,167 s. Priced from round 2's file times, the 26 of the last 60 merges that ran chosen tests: mean 104 files, 2,184 s; 4 more ran the whole suite | 52 test files, 181 s; the same 26: mean 77 files, 709 s; none runs the whole suite. Prices run about twice the real time, before and after | 26 sweeps are 66% of the test time. Of 20 test failures named by 11 red pull request runs, the old choice held 10 and the new one 10, not the same ones. One changed file's near test used to hide another file's only tests. A first version told sweeps by any three sizes, cards too, and seven app files no longer ran the test of their own name: review found it by breaking one. |
| 5 | Instructions: each app rule is said once (`frontend/docs/app-rules.md`, quoted by the brief of every screen and app area; `frontend/CLAUDE.md` repeats only the three no single test holds), `docs/claude-architecture.md` keeps only what no docstring or test says, the deploy rules without their history | Tokens, by `tool/context_budget.py --report`: all instructions 94,782; a screen builder 8,045 (mean of 13 briefs), a server builder 6,878, a tool builder 6,397; `docs/claude-architecture.md` 276 lines | 90,130; 7,538; 5,982 (278 of that drop is a test helper the meter wrongly took for reading); 5,594; 167 lines | `just brief <screen>`, every app builder's first step, had crashed since round 4: a name moved between tools, and the check on such names did not read tools loaded by their path. It does now. The page said every hook lets a command through when it crashes; two of them block. |
