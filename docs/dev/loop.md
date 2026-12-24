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

One short line a round, here and in the other loops' logs: the numbers that show it, and what the next round
must know. How it was measured belongs in the pull request; older, longer lines are in `git log -p`.

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | Recorded breaks off pull requests, the 55 of secrets and live data once a week (#419) | 149 s and 376 s a run | 0 s | 18 red steps on record, none a bug in the game. |
| 2 | Widget Tests in five parts, a test file per core | Longest part 12.3 minutes | 9.4 | flutter cuts inside each file, so a test that leans on an earlier one, or counts over a whole file, sees only its part. |
| 3 | The hand-over keeps what piece-check passed; the slow sweeps are GitHub's (#448) | 34.7 minutes for one end-board change | 3.2 | A far test's failure is now heard on the pull request, not in the hand-over file. |
| 4 | piece-check runs the edited tests, each changed file's nearest and the one of its own name | 134 test files, 1,167 s for #399 | 52 files, 181 s | 26 sweeps are 66% of the test time. The old and new choice each held 10 of 20 known failures, not the same ones. |
| 5 | Instructions: each app rule is said once | 94,782 tokens | 90,130 | `just brief <screen>` had been broken for a round: a name moved between tools. |
