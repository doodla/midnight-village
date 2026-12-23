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
- Instructions: `docs/claude-architecture.md` (278 lines), `docs/dev/`, agents, skills, both CLAUDE.md files.
- The hand-over repeats what piece-check just passed (#448); `just brief` takes two minutes (#446).
- Widget Tests: 10 to 12 minutes in each of three parts, still the longest wait on a pull request.
- `just prove-guards --list`, which runs nothing, waits for a slot in the heavy queue (minutes when it is busy).
- Guardrail tests that hold a wording or a tool nobody uses.
- `just replay`: b01, b10 and b14 are broken, their fixes no longer reverse on today's screens (12 of 15 bugs still replay).

## Log

Start, 23 December 2026 (lines): `tool/` 30,043; `.claude/` 25,997; `docs/dev/` 5,555; workflows 1,328.
Main's last green run: Backend tests job 8.8 min, Analyze and Format 9.9, Widget Tests 12.4 (longest part).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | Recorded breaks off pull requests, only the 55 of secrets and live data kept, once a week (#419) | A pull request's run spent 149 s (Backend Checks) and 376 s (Analyze and Format) on them, mean of the 60 newest green runs; `tool/` 30,043 lines, `.claude/` 25,997 | 0 s and 0 s; `tool/` 26,490, `.claude/` 25,140; one weekly run of 9.7 minutes on a 16 GB machine, all 55 caught | 18 red "guards bite" steps on record, none a bug in the game. The wait on a pull request does not shrink: Widget Tests is longer than both. |
