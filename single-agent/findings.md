# Single agent or many: what Anthropic says, and what it means for Midnight Village

Researched 29 November 2026. Every quote below was read on the Anthropic page itself (anthropic.com,
claude.com, code.claude.com, github.com/anthropics). Third-party write-ups were used only to find
the pages. Some quotes are fragments, because the fetch tool cuts quotes at about 125 characters;
where that matters it is marked.

## Short answer

The piece the owner remembers is real. It is **"Building agents: When to fold subagents into your
main agent loop"** (claude.com, 22 October 2026, Diane Sarkis, Anthropic's Applied AI team). It does
recommend one main agent over many subagents. But it is about **product agents companies build on
Claude Platform** (a router in front of specialist agents), not about a coding team building a
codebase. It also keeps subagents for three named cases, and two of them are exactly what we use
them for: a fresh context when one loop gets too heavy, and independent checking.

Across all the pieces, Anthropic agrees on three things:
1. One agent should own work that shares context. Do not split one job by type of work (planner,
   coder, tester), because detail is lost at every hand-off.
2. A separate checker who did not do the work is worth having. A builder grades its own work too
   kindly.
3. **One owner for the whole end-to-end result.** Each part scoring itself well does not show the
   whole works. This is the fault we keep having.

---

## 1. What Anthropic says, piece by piece (newest first)

### A. "Building agents: When to fold subagents into your main agent loop"
- 22 October 2026. Diane Sarkis (Applied AI).
- https://claude.com/resources/articles/building-agents-when-to-fold-subagents-into-your-main-agent-loop
- Recommendation: "using fewer subagents in favor of progressively disclosed context and tools"
  "can improve quality while reducing cost and latency." And: "a single agent with skills frequently
  outperformed both the one-prompt-for-everything design and the subagent design".
- Why now: "starting with Opus 4.5, models became capable of managing far more in a single loop
  than most teams expected."
- When to keep subagents: "To be clear, subagents still have their place, including at the research
  frontier." "Use them when:"
  - "A single agent loop hits measurable performance degradation from context bloat, or"
  - "Multiple tasks need to be tackled in parallel with fresh context windows that can be discarded
    once the task is done, or"
  - "A single agent struggles to select appropriate tools or there are conflicting instructions in
    the system prompt."
  - and: "They are effective at verification, parallel work, and modular permissioning."
- What goes wrong with many agents: they "often lose details in the back and forth"; sprawl of
  "hundreds of overlapping subagents with no enforced standards and no specific owner"; "Each call
  still hands back a lossy summary"; "Every call is a nested model loop that adds latency".
  On testing: "Everyone adds their own evals that are overly optimized for their subtask." "No one
  owns or maintains the whole set, and leadership makes decisions based on watered-down, overly
  localized scores."
- What goes wrong with one agent: it "requires discipline: a carefully managed system prompt";
  "once you exceed 30-50 tool definitions in the system prompt, tool choice tends to degrade."
- How to decide: measure first. "Build a small end-to-end eval before the first merge." "a set of 10
  golden examples is enough to start". Fold one subagent at a time and "Compare eval performance
  with and without the subagent."
- Ownership: "One central team should own end-to-end quality and the system prompt, vetting every
  new tool and eval before it ships."
- Evidence: one unnamed customer saw "a roughly 2x faster runtime" with one loop. Anthropic
  "reduced Claude Code's system prompt for more advanced models by over 80%". No coding-specific
  numbers.
- Companion kit: https://github.com/anthropics/single-agent-loop-kit. Its README: "The kit does not
  assume a single loop always wins. It measures." And: "Parallel research across fresh contexts,
  independent verification, or work that reads far more than the main agent needs afterwards are
  good reasons to keep a subagent."

### B. Claude Code documentation (current, read 29 Nov 2026; the pages carry no date)
- Best practices: https://code.claude.com/docs/en/best-practices
  - Its table "What you can stop doing" drops two old habits. "Use subagents to protect your context
    window": "Running out of context is rarely the problem anymore. Subagents are still great for
    parallel work, keeping noisy output out of your way, and independent review, but each of those
    costs extra tokens."
    "Delegate to a subagent for a better answer": "Handing the same task to a subagent doesn't make
    the answer any better. A fresh reviewer does help, because it hasn't seen your reasoning, which
    is a different thing from delegating."
  - On cost: "a fresh subagent first has to gather context your conversation already had, so it can
    end up *slower* than doing the task where you are."
  - On long sessions: "`/clear` between tasks is still worth doing, because a focused context gets
    you better answers and costs less." "after two failed corrections run `/clear` and write a
    better prompt instead of a third." "If you don't need the history at all, a fresh session still
    costs less."
  - On reviewers: "A reviewer that's asked to find problems will always find *something*. If you fix
    every finding, you end up with extra abstraction layers and tests for cases that can't happen."
    It suggests adding "skip style" to review prompts.
  - On long unattended runs: "make sure it knows what done looks like, can check its own work, and
    can only touch what it should."
- Subagents: https://code.claude.com/docs/en/sub-agents
  - Use the **main conversation** when "The task needs frequent back-and-forth or iterative
    refinement" or when "Multiple phases share significant context, such as planning,
    implementation, and testing".
  - Use **subagents** when "The task produces verbose output you don't need in your main context",
    to "enforce specific tool restrictions", or when "The work is self-contained and can return a
    summary".
  - Resumed subagents "retain their full conversation history". It also notes: "Before v2.1.304, a
    subagent that Claude messaged or resumed right after it finished could forget its most recent
    work."
- Agent teams: https://code.claude.com/docs/en/agent-teams (experimental)
  - "For sequential tasks, same-file edits, or work with many dependencies, a single session or
    subagents are more effective."
  - "Two teammates editing the same file leads to overwrites. Break the work so each teammate owns a
    different set of files."
  - "Letting a team run unattended for too long increases the risk of wasted effort."

### C. "How and when to use subagents in Claude Code"
- 7 April 2026. No author listed. https://claude.com/blog/subagents-in-claude-code
- "long sessions accumulate weight". Delegation is worth it when "Verification is needed without
  conversation history influencing the analysis" and when "Sub-tasks have no dependencies between
  them". For sequential work, "a single session handling the chain is usually cleaner." "keep
  tightly coupled changes in one context window." A fresh reviewer gives "cleaner, more objective
  feedback".

### D. "Scaling Managed Agents: Decoupling the brain from the hands"
- 8 April 2026. Lance Martin, Gabe Cemaj, Michael Cohen. https://www.anthropic.com/engineering/managed-agents
- Mostly about infrastructure. On harness habits: "those assumptions need to be frequently
  questioned"; context resets "had become dead weight" once Opus 4.5 stopped needing them.

### E. "Harness design for long-running application development"
- 24 March 2026. Prithvi Rajasekaran (Anthropic Labs). https://www.anthropic.com/engineering/harness-design-long-running-apps
- Setup: a planner, one generator that builds, and an evaluator that "used the Playwright MCP to
  click through the running application the way a user would."
- Why a separate checker: agents "reliably skew positive when grading their own work." "Separating
  the agent doing the work from the agent judging it proves to be a strong lever to address this
  issue." Making a standalone evaluator skeptical "turns out to be far more tractable".
- The solo run without the harness: "the actual game was broken"; "the central feature of the
  application simply didn't work." The harness cost "over 20x more" but the quality difference was
  "immediately apparent".
- The checker needs tuning: "Out of the box, Claude is a poor QA agent." It would "identify
  legitimate issues" and then "talk itself into deciding they weren't a big deal and approve the work
  anyway". The fix was to "read the evaluator's logs, find examples where its judgment diverged from
  mine".
- Fresh start or summary: "A reset provides a clean slate." "While compaction preserves continuity,
  it doesn't give the agent a clean slate."
- As models improved he removed parts. Sprints were removed. Context resets were dropped because
  Opus 4.5 "largely removed that behavior". Planner and evaluator were kept: "each continued to add
  obvious value". The evaluator moved "to a single pass at the end of the run".
- When the evaluator is worth it: "It is worth the cost when the task sits beyond what the current
  model does reliably solo"; otherwise it "became unnecessary overhead".
- "every component in a harness encodes an assumption about what the model can't do on its own",
  and these "can quickly go stale as models improve".

### F. "Building a C compiler with a team of parallel Claudes"
- 5 February 2026. Nicholas Carlini. https://www.anthropic.com/engineering/building-c-compiler
- 16 agents in parallel and "I don't use an orchestration agent." It worked while the tasks were
  independent. On one big task: "Every agent would hit the same bug, fix that bug, and then
  overwrite each other's changes." "it's important that the task verifier is nearly perfect,
  otherwise Claude will solve the wrong problem."

### G. "Building multi-agent systems: When and how to use them"
- 23 January 2026. Cara Phillips and others. https://claude.com/blog/building-multi-agent-systems-when-and-how-to-use-them
- "Start with the simplest approach that works, and add complexity only when evidence supports it."
- There are "three situations where multiple agents consistently outperform a single agent":
  context pollution, parallel tasks and specialization. "Outside these situations, the coordination
  costs typically exceed the benefits."
- Cost: "multi-agent implementations typically use 3-10x more tokens than single-agent approaches
  for equivalent tasks."
- **On coding, the key point:** splitting "by type of work (one agent writes features, another
  writes tests, a third reviews code)" is "problem-centric decomposition (often
  counterproductive)": "Each handoff loses context." Instead, "an agent handling a feature should
  also handle its tests". In a test with "planner, implementer, tester, reviewer", "the subagents
  spent more tokens on coordination than on actual work."
- Verification is the exception: "a verifier can blackbox-test a system without needing the full
  history of how it was built." Its known fault: it "runs one or two tests, observes them pass, and
  declares success". "Without explicit requirements for comprehensive validation, verification agents
  take shortcuts." It advises: "Direct the verifier to attempt inputs that should fail and confirm
  they do."
- On change over time: "this calculus continues to evolve as models improve". Stronger orchestrators
  "are increasingly able to evaluate subagent work directly without a separate verification step".
  Verifiers "remain valuable ... when you want to enforce explicit verification checkpoints."

### H. "2026 Agentic Coding Trends Report" (PDF, Claude-branded)
- No date printed. The file's metadata says it was last edited 12 January 2026.
  https://resources.anthropic.com/hubfs/2026%20Agentic%20Coding%20Trends%20Report.pdf
- This is a forecast, not a study. "Trend 2: Single agents evolve into coordinated teams". Its
  prediction: "Multi-agent systems replace single-agent workflows". The evidence is customer stories
  only. It is the one piece pointing the other way.

### I. Older background (2024-2025)
- "Effective harnesses for long-running agents", 26 November 2025, Justin Young:
  https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents
  Work "on only one feature at a time". Hand-off between sessions goes through "the
  claude-progress.txt file alongside the git history". Failure modes: "Claude declares victory on
  the entire project too early"; it did well at end-to-end checks "once explicitly prompted to use
  browser automation tools". Open question: "it's still unclear whether a single, general-purpose
  coding agent performs best across contexts" or "if better performance can be achieved through a
  multi-agent architecture".
- "Effective context engineering for AI agents", 29 September 2025:
  https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents
  "Context, therefore, must be treated as a finite resource with diminishing marginal returns."
  "Note-taking excels for iterative development with clear milestones". "Multi-agent architectures
  handle complex research and analysis where parallel exploration pays dividends."
- "How we built our multi-agent research system", 13 June 2025:
  https://www.anthropic.com/engineering/multi-agent-research-system
  Many agents beat one by "90.2%" on research, at "about 15× more tokens than chats". "most coding
  tasks involve fewer truly parallelizable tasks than research"; "some domains that require all
  agents to share the same context are not a good fit for multi-agent systems today." The lead
  saves its plan because over "200,000 tokens it will be truncated".
- "Building effective AI agents", 19 December 2024: https://www.anthropic.com/engineering/building-effective-agents
  "we recommend finding the simplest solution possible, and only increasing complexity when needed".

## 2. Do they agree? What changed?

They mostly agree. The direction over time:
- **2024-2025:** start simple. Many agents win on wide research (June 2025). Coding is named as a
  poor fit for splitting. In November 2025, single versus many for long coding is "still unclear".
- **January 2026:** many agents only in three situations. Never split one job by type of work. Keep
  a verifier, but it needs strict instructions. Stronger models need fewer verifiers.
- **February to April 2026:** parallel agents work only on independent tasks with a near-perfect
  test (C compiler). For long builds, one builder plus a separate evaluator that uses the app like a
  user (March). Parts of the harness were dropped as models got better.
- **October 2026:** fold most subagents back into one main loop. Measure with an end-to-end eval
  before and after each change, and give end-to-end quality one owner.
- **Current Claude Code docs:** the old idea of using subagents to save context is "gone". A fresh
  reviewer is still recommended. `/clear` between tasks is still recommended, for better answers.

The one outlier is the January 2026 Trends Report. It predicts teams of agents taking over, but it
is marketing-style forecasting, while the engineering posts are measurements. Two things never
change from piece to piece: **checking stays separate from building**, and **work that shares
context stays in one agent**.

## 3. What this means for us

How we work (from the repo): `docs/dev/running-the-work.md:13-19` (one builder, one fresh reviewer),
`:39-42` (two sessions; "Step back often and look at the whole game"), `:80-92` ("A fresh agent for
each step (build, fix, merge main) ... never one resumed builder"; about 150 calls per piece), and
the agent list in `docs/claude-architecture.md:194-210`.

Note: your brief says the second session builds design items. `running-the-work.md:39-41` says the
two sessions are "the coordinating one (design and the app) and the codebase health one (checks,
hooks, setup, docs, the server queue)". One of the two needs updating.

**Fresh builder per step: supported, with one caution.**
- Supported. We measured resumed builders making 300-600 calls and drifting. That is the October
  piece's first exception ("measurable performance degradation from context bloat"), measured the
  way it asks. A fresh start is the "clean slate" of the March piece, and the docs' "/clear ...
  better answers".
- Caution. The January piece says splitting one job across agents "loses context" at each hand-off,
  and the docs say a fresh agent "can end up *slower*". Our fix step is a hand-off: a new agent
  learns the piece from a note. The guidance would test whether a builder that is still small (well
  under the 150-call cap) does better fixing its own findings than a stranger does. The docs' note
  that resumed subagents could forget recent work before v2.1.304 may explain part of the old
  drift.
- Agrees with us. One builder owns a piece's code and its tests ("an agent handling a feature should
  also handle its tests"). We do not split by role (planner, coder, tester).

**Separate reviewer: strongly supported.** Every piece agrees: a reviewer who did not build it, told
to be skeptical. Two cautions already half-covered here:
- Without explicit, complete criteria, a reviewer "take[s] shortcuts". Our reviewer's must-fix needs
  rerunnable evidence (`.claude/agents/frontend-code-reviewer.md:20-23`), which is good.
- "A reviewer that's asked to find problems will always find *something*." Our "consider" list
  helps. Fixing every finding is what the docs warn against.

**Two sessions: supported as long as they own different files.** The agent-teams docs: "each
teammate owns a different set of files". Splitting into app and design on one side and checks, hooks
and docs on the other is a split by context, the kind the January piece approves. Anthropic says
nothing about two people-facing sessions messaging each other. That part is not covered.

**The lead as a long-lived coordinator: argued against as it is now.** At about 860k tokens per turn,
the lead is past every size Anthropic mentions. The research system saves its plan at 200k. The docs
say a session past about 200K that sits idle gets compacted, and that "a focused context gets you
better answers". The March piece prefers a reset to a summary for a clean slate. The memory post
(6 Nov 2026) and the harness posts carry work across fresh sessions in files, not in one long memory.
The owner's remark ("Agents can drift, including you as context gets huge") matches this. We already
have the files a fresh lead would start from: `docs/dev/owner-feedback.md` ("it is what a new session
starts from"), `docs/dev/status.md` and `docs/dev/owner-board.md`. What the guidance supports is a
lead that hands over to a fresh lead on purpose. No piece gives a token number for coordinators in
Claude Code; that part is inference.

**A dedicated play-tester that plays the merged game: supported. It is the clearest gap.**
- The October piece names our fault: "No one owns or maintains the whole set", "One central team
  should own end-to-end quality", "Build a small end-to-end eval before the first merge", "10 golden
  examples is enough to start".
- The March piece shows the method: an evaluator that clicks "through the running application the
  way a user would". There, the solo build had a broken game whose "central feature ... simply didn't
  work". The November 2025 piece says to do "all testing as a human user would".
- Conditions Anthropic attaches. (1) It must have a fixed, complete script; otherwise it "runs one or
  two tests ... and declares success". (2) It starts out "a poor QA agent". It has to be tuned by
  comparing its verdicts with the owner's, using the owner's live-app reports. (3) It is worth its
  cost only where the job is beyond what the builder does reliably alone. A whole game across
  several phones and phases is exactly that.
- We already have the parts. Whole games against a real backend
  (`docs/dev/debug-harness/contract.md:3-5`, `just test-harness`, `backend/tools/game_driver.py`).
  Screens a first-time player sees (`just playtest-pack`). Our status page shows the gap:
  "Nothing built on 28 November was tried on a real phone" (`docs/dev/status.md:14`); "The speed
  report is empty until a whole game is played" (`:17`).
- Our `player-experience` agent cannot do this job. It has only `Read, Grep, Glob`
  (`.claude/agents/player-experience.md:6`), so it reviews pictures it is given and cannot play.
- Ownership caution: the October piece puts end-to-end quality with **one owner**, not with another
  helper. The play-tester reports; the lead owns its list of games and acts on what it finds.
  Otherwise it becomes one more piece with an owner while the whole game still has none.

**What the guidance does not cover:** people-facing coordinators running for days; two sessions on
two machines; judging screens by eye or design taste; and a live server that migrates on every merge.
It also does not cover our cost from re-reading pictures, which was the real cause of the 300-600
calls (`running-the-work.md:82`).

## 4. Changes worth trying (at most three)

**1. A play-tester that owns "does the whole game work", with a fixed set of golden games.**
- Change: a new `.claude/agents/play-tester.md` (sonnet or opus; tools Read, Grep, Glob, Bash). It
  runs a fixed list of about 10 whole games through the debug harness and game driver after every
  merge that touches the server or a screen, and reads `just playtest-pack` pictures through `eyes`.
  It reports pass or fail per game, with evidence. The list lives in a new
  `docs/dev/golden-games.md`; examples: 3 phones, 5 phones, Robber swaps the Seer, a tie vote, a
  late join, play again. Also: `docs/dev/running-the-work.md` (a step after merge: "the lead owns the
  golden games"), and `docs/claude-architecture.md` (`tool/gen_docs.py --fix`), because a `.claude/`
  change must update it.
- Tuning: for two weeks, compare each owner live-app report in `docs/dev/owner-feedback.md` with what
  the play-tester said about the same build. Where they differ, fix its instructions.
- Better if: faults that reach the owner's live play fall over 2-3 weeks, and more "Known faults" in
  `docs/dev/status.md` are found by the play-tester before the owner finds them. Worse if it passes
  builds that the owner then finds broken.

**2. The lead hands over to a fresh lead on purpose.**
- Change: one paragraph in `docs/dev/running-the-work.md`: at a set point (after each merged piece,
  or when the lead's context passes about 200k tokens), the lead brings `docs/dev/status.md` and
  `docs/dev/owner-feedback.md` up to date, then a fresh lead session starts from them. No new
  tooling is needed to try it.
- Better if: the owner corrects forgotten instructions less often ("I already said ..."), the lead
  re-asks already-settled questions less often, and tokens per lead turn fall. Run 1-2 weeks and
  count both from the conversation. Worse if a fresh lead loses decisions that live only in chat.
  That would show the files are missing something, which is worth knowing too.

**3. A small trial: the builder fixes its own review findings when it is still small.**
- Change: in `docs/dev/running-the-work.md` "Lean helpers", allow this for the next 5 pieces: if the
  builder ended under about 80 calls and opened no pictures itself, the same builder fixes the
  reviewer's must-fix list. Otherwise use a fresh one, as now.
- Better if: compared with the last 5 pieces, fix rounds per piece and total calls per piece go down,
  with no rise in second-review findings. If not, keep the rule as it is; the guidance does not
  demand this change.

No change recommended to: the separate fresh reviewer, the two-session split, or the rule against
splitting by role.

## 5. What I could not find or verify

- No Anthropic **research paper** (anthropic.com/research) recommends a single agent. The
  single-agent recommendation is a claude.com article from the Applied AI team, aimed at enterprise
  product agents. It gives one unnamed customer's "2x faster" figure and no coding-specific data.
- The October piece does not say one agent should own a whole long coding job. The closest coding
  guidance is in the January 2026 piece (feature with its tests in one agent) and the Claude Code
  docs (keep phases that share context in the main conversation).
- The best-practices, subagents and agent-teams doc pages carry no publication date; I read them on
  29 November 2026. The April 2026 subagents blog lists no author. The Trends Report prints no date;
  12 January 2026 is file metadata.
- A secondary blog spoke of a January 2026 "retrospective" walking back the 90.2% research result. I
  found no such Anthropic piece. The January 2026 multi-agent article is the nearest match, and it
  does not withdraw the figure.
- Secondary-only claims I did not rely on: a counterexample where folding broke a working flow (an
  aggregator site); "Fable 5.1" mentions; and an April 2026 preprint on equal-compute comparisons.
- Some quotes are fragments because of the fetch tool's quote length limit. The wording quoted is
  exact.
