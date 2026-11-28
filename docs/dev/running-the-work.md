# Running the work

For the session that talks to the owner and hands work out. Someone given one piece of work
does that piece and reports; the rest of this page is not theirs to do.

## The shape of a piece

GitHub Issues is the tracker: one issue for a piece, one pull request for an issue, whose
description says "Closes #N". `docs/dev/status.md` links to the issues and repeats nothing from
them. What needs the owner's eyes or a decision goes on the owner's board
(`docs/dev/owner-board.md`), never in an issue alone.

1. One builder, in its own worktree with its own `DB_NAME`, gets a brief that names
   `just brief <screen or area>` and the task, so nothing is paraphrased from memory. It commits
   in small steps that each pass the checks, and hands over with `just handover <file>` only.
   The reader starts from that file and its contact sheets, not from the builder's summary.
2. One fresh reviewer, not given the builder's conclusions, reads the change and looks at the
   pictures. The builder fixes what it found; this session checks the fixes against the list.
   A second review only for a serious finding in the server or the game's rules.
3. Anything visible goes to the owner as before and after pictures before it merges.
4. The piece becomes its own pull request (the owner's standing way of working), squash-merged
   when its checks are green, its title in the commit style. Nothing unfinished merges; no giant
   changes. A builder never continues on a branch whose pull request was squashed: the next
   piece's branch starts from main.

## The wall is GitHub

The commit gate runs only what takes seconds; every required check runs on GitHub
(`docs/claude-architecture.md`, "GitHub: the wall", lists them).

- A piece merges only when every GitHub check on its head commit is green: never on red, never
  while a check is still running.
- A red check is read, not re-run: find the cause (the job's log, the uploaded pictures) and
  fix it. A job is re-run at most once, and only after saying why it is believed flaky; a
  second red is a cause to find.
- To know before you push: `just gate-full`.
- A change to words or screens runs `just test-harness` before its pull request.

Two sessions run the work: the coordinating one (design and the app) and the codebase health one
(checks, hooks, setup, docs, the server queue), each on its own machine and branch, talking
through the remote `send_message` tool. No other cloud sessions. Step back often and look at the
whole game, not the last report.

## Heavy work

**The waiting rule.** A command that may take more than two minutes (a test suite, a build,
`just screens`, `just phone-frames`, `just handover`): start it once with `run_in_background`,
end your turn, you are woken when it exits. Never poll with a sleep loop: a hook refuses it
(`.claude/hooks/poll_guard.py`).

**The queue.** Every heavy recipe goes through `tool/heavy.py` (`just heavy <command...>`): a few
slots, the rest wait in order and say where they stand; `just heavy --status` shows who holds
one, who waits and the last runs with their peak memory. A speed measurement takes every slot
(`--alone`). `HEAVY_SLOTS=n` overrides the count.

Why 3 slots (27 November 2026, 15 GB and 4 cores): the largest job peaked at 3.2 GB
(`just screens 390 strict`; the frontend suite 2.1 GB, a web release build 2.5 GB,
`just phone-frames` 2.6 GB), so with a job counted at 4 GB and 3 GB left for the system,
(15.7 - 3) / 4 gives 3. Five Flutter builds at once restarted the machine. Re-measure when the
machine changes.

## Who does what

A hook refuses any worker that is not on an allowed model with an effort set
(`.claude/guardrails/config.toml`).

- Only this repo's agents (`.claude/agents/`): a built-in (`general-purpose`, `claude`, `Explore`,
  `Plan`), a fork or an untyped call carries the owner's connectors and is refused.
- Only `opus`, `sonnet` or `haiku`. Never this session's own model, never a fork (a fork
  inherits this session's model): start a fresh worker with the context in its brief.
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
So:

- A fresh agent for each step (build, fix, merge main), with a short note of where things stand;
  never one resumed builder.
- Size a piece to finish within about 150 calls; a builder near that hands back what is left.
- Builders do not open screenshots one by one: they hand the PNGs to `eyes` or view one
  `just contact-sheet`.
- Small jobs (a lookup, running checks, a fact-check, bookkeeping, an exact edit) go to `worker`.
- A brief points at files and stays short; it does not paste them.
- This session still judges the screens by eye, as before and after pictures.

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
