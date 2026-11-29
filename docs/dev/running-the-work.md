# Running the work

For the session that talks to the owner and hands work out; its role and procedures are the
skills `chief-of-staff`, `to-spec`, `to-tickets`, `implement-spec` and `retro`. Someone given one
piece of work does that piece and reports; the rest of this page is not theirs to do.

## The shape of a piece

GitHub Issues is the tracker; a pull request's description says "Closes #N".
`docs/dev/status.md` links to the issues and repeats nothing from them.

- Anything visible goes to the owner as before and after pictures before it merges.
- The builder fixes what its reviewer found; this session checks the fixes against the list.
  A second review only for a serious finding in the server or the game's rules.
- Nothing unfinished merges; no giant changes. A builder never continues on a branch whose pull
  request was squashed: the next one starts from its base.

## The wall is GitHub

The commit gate runs only what takes seconds; every required check runs on GitHub
(`docs/claude-architecture.md`, "GitHub: the wall", lists them).

- A piece merges only when every GitHub check on its head commit is green: never on red, never
  while a check is still running.
- A red check is read, not re-run: find the cause (the job's log, the uploaded pictures) and
  fix it. A job is re-run at most once, and only after saying why it is believed flaky; a
  second red is a cause to find.
- A change to words or screens runs `just test-harness` before its pull request.

Two sessions run the work: the coordinating one (design and the app) and the codebase health one
(checks, hooks, setup, docs, the server queue), each on its own machine and branch, talking
through the remote `send_message` tool. No other cloud sessions.

## Heavy work

**The waiting rule.** `just handover` runs its slow steps in the background: hand back
without waiting; to block, `just handover --wait <file>` (exit 3: again). A command that may take more than two minutes (a test suite, a build,
`just screens`, `just phone-frames`): start it once with `run_in_background`, end your turn,
you are woken when it exits. Never poll with a sleep loop: a hook refuses it
(`.claude/hooks/poll_guard.py`).

**The queue.** Every heavy recipe waits for a slot of `tool/heavy.py` (its docstring).

## Who does what

A hook refuses any other worker (`.claude/guardrails/config.toml`):

- Only this repo's agents (`.claude/agents/`): any other carries the owner's connectors.
- Only `opus`, `sonnet` or `haiku`, with an effort set; never this session's own model, so never a
  fork: a fresh worker, its context in its brief.
- Haiku is on trial at the owner's request (22 Nov 2026: "Haiku will go a long way and it's
  faster"), only for work whose result something else checks (a test, a check script, a
  reviewer): lookups, running checks, fact-checks, bookkeeping from given facts, exact edits; a
  small fix only with a reviewer after it; not yet design, anything players see, the server or
  the game's rules.
- Opus for design-heavy or tricky work and for reviews. Sonnet for well-specified work and
  lookups.
- Effort: `low` for lookups, `medium` for routine edits, `high` for design and review.

## Lean helpers

A picture read once is re-read on every later call; one resumed builder made 300-600 calls.
So a fresh agent for each step (build, fix, merge main), never one resumed builder. Builders
hand PNGs to `eyes` or view one `just contact-sheet`. Small jobs (a lookup, running checks, a
fact-check, bookkeeping, an exact edit) go to `worker`.

## The two critics

Every piece a player can see, and every mock, goes as pictures (a contact sheet first) to
`critic-editor` (what to cut or merge) and `critic-art-director` (type, hierarchy, density,
consistency) before the owner's board. Their top issues are fixed or answered in one line each.
They do not replace the code reviewer.

## Outside this repository

- Never open or read https://github.com/mankidev/antialgorithm in this session. A worker may,
  and must not reproduce it in its report.

## The owner

What needs the owner's eyes or a decision goes on the owner's board (`docs/dev/owner-board.md`).
Their reports from the live app, in their words, and what is in flight:
`docs/dev/owner-feedback.md`. Keep it current: it is what a new session starts from.
