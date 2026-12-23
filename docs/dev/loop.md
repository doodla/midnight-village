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
- The recorded breaks on every pull request (#419): 294 s of Backend Checks, 442 s of Analyze and Format.
- Instructions: `docs/claude-architecture.md` (278 lines), `docs/dev/`, agents, skills, both CLAUDE.md files.
- The hand-over repeats what piece-check just passed (#448); `just brief` takes two minutes (#446).
- Widget Tests: 10 to 12 minutes in each of three parts, the longest wait on a pull request.
- Guardrail tests that hold a wording or a tool nobody uses.

## Log

Start, 23 December 2026 (lines): `tool/` 30,043; `.claude/` 25,997; `docs/dev/` 5,555; workflows 1,328.
Main's last green run: Backend tests job 8.8 min, Analyze and Format 9.9, Widget Tests 12.4 (longest part).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
