# Running the work

For the session that talks to the owner and hands work out (`chief-of-staff`). Someone given one
piece of work does that piece and reports; the rest of this page is not theirs to do.

## The shape of a piece

GitHub Issues is the tracker; a pull request's description says "Closes #N" when it finishes the
issue. Issues, pull requests and commit messages are public: paraphrase the owner in them.
`docs/dev/status.md` links to the issues and repeats nothing from them.

- Anything visible goes to the owner as before and after pictures before it merges.
- The builder fixes what its reviewer found that blocks (below); this session checks the fixes
  against the list. A second code review only for a serious finding in the server or the game's rules,
  or a piece that touches who sees what, sign-in, the database or money.
- A change players feel gets one code review, then one play on several real phones by a fresh
  `frontend-code-reviewer` told to play it (`just phones`), at full time. Its faults go to the author at once.
- At most two rounds of fixes per piece. At the limit, ship what passes and file the rest as
  later tickets; going further is the owner's call, not this session's.
- Nothing unfinished merges; no giant changes. A builder never continues on a branch whose pull
  request was squashed: the next one starts from its base.

## What blocks a piece

Every reviewer sorts each finding into "blocks" or "later ticket". A finding blocks only for:

- a failing test or check;
- a defect a player would hit: wrong or broken behaviour, a crash, a leak of hidden information;
- a risk to live data;
- a defect in the machinery that stops the work: a hook or guard that crashes, or silently stops
  doing its job;
- a leak of the owner's private words, or of the memory artifact's address, into the repository
  (it is public);
- a break of the owner's written words (his local play reports, `.claude/lead/owner-feedback.md`, a spec, his words in the brief),
  quoted.

Everything else is a "later ticket": filed against the piece, never a reason to send it back. Taste,
polish, a better way, a test that could be stronger, a name: later tickets. A "blocks" comes with
its evidence (the command and its output, `file:line` and the input, the picture and the spot, the
quote).

## The wall is GitHub

Every required check runs on GitHub (`docs/claude-architecture.md`, "GitHub: the wall", lists them).

- A piece merges only when every GitHub check on its head commit is green: never on red, never
  while a check is still running. The release session merges it,
  nobody else, with `just release --merge <PR>`, which keeps the turns
  (`docs/dev/deploy-vercel.md`, "Without waiting twice, and groups").
- A red check is read, not re-run: find the cause (the job's log, the uploaded pictures) and
  fix it. A job is re-run at most once, and only after saying why it is believed flaky; a
  second red is a cause to find.
- **A check added to the wall is a settings change only the owner can make** (this repo's agents get a
  403 on rulesets). `docs/dev/main-ruleset.json` and `docs/dev/rulesets/spec-branches.json` say what it
  should be. Either: repo Settings, Rules, Rulesets, "main is the wall", under "Require status checks to
  pass" add the check (it is offered once it has run on a pull request), then Save; or
  `gh api repos/doodla/midnight-village/rulesets` for the ruleset's id, then
  `gh api -X PUT repos/doodla/midnight-village/rulesets/<id> --input docs/dev/main-ruleset.json`.
  Until then the new check runs and shows on every pull request but does not block a merge.

Two sessions run the work: the coordinating one (design and the app) and the codebase health one
(checks, hooks, setup, docs, the server queue), each on its own machine and branch, talking
through the remote `send_message` tool. No other cloud sessions.

## Heavy work

**The waiting rule.** A long check is a job: start it, carry on, ask once at the end with
`just heavy --ask <job>` (under 3.5 minutes; exit 3: ask again). Never poll (a hook refuses it: `.claude/hooks/poll_guard.py`).

**The order.** Push once, when you think the piece is done. `just handover <file> --draft <words>` opens the pull request
as a draft and draws the pictures; GitHub runs only its fast checks on a draft. The one reading and the one play start
together. Collect everything they find and mend it in one push. Mark it ready: GitHub runs the full round. Green, and the
lead says yes: it merges. No second hand-over, unless the mend changed a picture: GitHub's
green decides, and `just handover <file>` says it if you ask. Join main only when it clashes, or when Releases asks. While Releases
says GitHub's queue is full, only pieces in its next two groups push; the others collect commits.

**Never wait for another piece to land.** Two on the same page: build the second on the first one's branch at once and
say "stands on #N" in its pull request; the second lands in the group right after the first, with one join if it clashes.
Never a third on a second. If the first is red for more than one round, the second goes back onto main.

**The queue.** Every heavy recipe waits for a slot of `tool/heavy.py` (its docstring).

## Who does what

A hook refuses any other worker (`.claude/guardrails/config.toml`):

- Only this repo's agents (`.claude/agents/`): any other carries the owner's connectors.
- Only `opus`, `sonnet` or `haiku`, with an effort set; never this session's own model, so never a
  fork: a fresh worker, its context in its brief.
- Haiku is on trial at the owner's request (22 Nov 2026: it goes a long way and is
  faster), only for work whose result something else checks (a test, a check script, a
  reviewer): lookups, running checks, fact-checks, bookkeeping from given facts, exact edits; a
  small fix only with a reviewer after it; not yet design, anything players see, the server or
  the game's rules.
- A call that overrides an agent's model or effort: opus and `high` for design and review,
  sonnet and `medium` for well-specified work, `low` for lookups.

## Lean helpers

A picture read once is re-read on every later call; one resumed builder made 300-600 calls.
So a fresh agent for each step (build, fix, merge main), never one resumed builder. Builders
view one `just contact-sheet`.

## The two critics

When they run: their descriptions. Their top issues are fixed or answered in one line each.
A moment new to players, before any yes: `eyes` gets its picture alone and "what is this, and why is it
there?". It cannot say: no yes.

## Outside this repository

- Never open or read https://github.com/mankidev/antialgorithm in this session. A worker may,
  and must not reproduce it in its report.

## The owner

What needs the owner's eyes or a decision goes on the owner's board (`docs/dev/owner-board.md`).
Their reports from the live app: `docs/claude-architecture.md`, "The owner's words and the lead's notes".
