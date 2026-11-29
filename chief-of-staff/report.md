# Pocock's "chief of staff": findings

## 1. Where it is, how old, licence, length
- It is a Claude Code skill, not a plain command. Repo: https://github.com/mattpocock/skills (his own).
  File: https://github.com/mattpocock/skills/blob/bbadaa631c37af594e5a05c9cefacd9956136b18/skills/in-progress/chief-of-staff/SKILL.md
- Checked at commit bbadaa631c37af594e5a05c9cefacd9956136b18 (2026-11-27, main). Added 2026-10-05 (e47c149, "Added experimental chief-of-staff skill"). Last changed 2026-11-24 (742afa6). So about 8 weeks old and still moving. His folder README calls it "Beta ... can change or disappear without warning". Install line: `npx skills@latest add mattpocock/skills --skill=chief-of-staff`. It is user-invoked only (`disable-model-invocation: true`).
- Licence: MIT, "Copyright (c) 2026 Matt Pocock". Vendoring into a public repo is allowed if we keep the copyright and licence text with the copy (our `.claude/skills/NOTICE` already does this for pstack; same pattern).
- Length of the current text: 55 lines, 4,470 bytes (about 700 words). Plus a 5-line `agents/openai.yaml` (Codex setting; not needed).
- Saved, unmodified, in /tmp/claude-0/-home-user-midnight-village/7a52bb75-a72a-5fc5-84a2-52d40859fece/scratchpad/pocock/original/:
  - `chief-of-staff/SKILL.md`, `chief-of-staff/agents/openai.yaml`, `LICENSE`, `SOURCE.txt`, `in-progress-README.md`
  - `dependencies/` : `retro`, `to-spec`, `to-tickets`, `implement-spec`, `writing-for-agents` (each a whole skill folder). The current skill reads the first four by path (`../retro/SKILL.md` etc.). `writing-for-agents` is read by `retro`. Also `tdd` and `code-review` are called by implement-spec; not saved (not part of chief of staff itself).
  - `history/`: every earlier version that matters: first (5 Oct), 7a030a8, 2b47ffc, 6fd9479 (6 Oct), 5ae4816 (31 Oct), the one before the 24 Nov rewrite.
  - Whole clone: `.../pocock/repo/`.
- No hooks, no state file format, no scripts. The only "state" is the wiki, which is just markdown folders the agent writes (his skill does not fix a location).

### Which one he means, and which one the owner has
There are two eras:
- Old (6 Oct to 31 Oct): "pursue a long-running goal", two tracks (tactical and strategic), "pit of success", "no workarounds", "be relentless improving the environment". Commit 6fd9479 (2026-10-06) is the closest.
- Current (since 24 Nov, 4edd64a): rewritten to two jobs, delegate and remember (a dated wiki). The tactical/strategic framing and schedules are gone (his changeset says so).

The owner's variant (22 Nov 2026, file `owner-variant.md`) is the OLD era, close to 6fd9479. His wording "Directly Responsible Individual", "pit of success", "Be relentless..." match history 6 Oct. Two parts of the owner's variant are NOT in any version in his repo history (I searched the whole history): the "Procedures" section (spec, tickets, tracker, validate, preserve decisions) and "issues, PRs, and other persistent artifacts". "Start every subagent with a fresh context window" is in his repo only from 29 Oct. So the owner's copy came from somewhere else too (another post of his, or an edit). I could not find that source. I think the owner means the old-era text (that is what he pasted), but the current Pocock text is the one he publishes now; both are saved.

## Diff in words: the owner's variant against Pocock's 6 Oct text (6fd9479)
Added by the owner's variant:
- "Start every subagent with a fresh context window."
- A whole "Procedures" section: for large work, write a spec (problem, goals, constraints, acceptance), break into tickets with dependencies, track in an issue tracker, implement tickets checking each against the spec, preserve decisions and outcomes for later agents. (Pocock's current text has the same idea as "use to-spec, to-tickets, implement-spec", but not in the owner's words.)
- Pointers widened: "issues, PRs, and other persistent artifacts".
Removed:
- The front-matter (name, description, invoke-by-user only).
- The whole "Schedules" section (suggest recurring schedules) and "and schedules" in the first line.
Reworded or lost:
- Headings and bold are gone (plain text). "API's" becomes "APIs"; "_next_" loses its italics.
- First line: "co-ordinating subagents and schedules" becomes "coordinating subagents".
Last line "Introduce yourself to the other session ... and take over" is a one-off, not part of the command.
Kept word for word: DRI paragraph, the two tracks, "all work in subagents, protect your context", background agents to stay in dialogue, sparse communication and "don't duplicate", FIRST improve the environment, the pit-of-success list, the data-sources list, the "no workarounds" rule, "be relentless... every user message as an excuse".

## 2. What the agent is made to be and do (owner's variant, with Pocock's current text noted)
1. Role: chief of staff and the Directly Responsible Individual for one long goal. The session runs long and collects "tribal knowledge". It may think long-term.
2. Two tracks at once: tactical (finish the task now) and strategic (change the environment so the NEXT task goes better).
3. All work goes to subagents, run in the background, each with a fresh context. The chief's own context is kept free to talk with the user.
4. Briefs are short pointers to things that already exist (notes, commits, issues, PRs), not retyped copies. Same for replies.
5. Big work follows spec, tickets with dependencies, issue tracker, implement and check each against the spec, record decisions.
6. Before every piece of work, first ask how to improve the environment: constrained APIs, lint rules that force correctness, a CODING_STANDARDS file for reviewers; logs, a test database, a browser with screenshots; "no workarounds": fix a broken convention before the feature. Every user message is a reason to look for such improvements.
- Files kept: none are named. No plans, logs or state file. (Memory is "the session itself". Pocock's current text fixes this by adding the wiki.)
- What it tells the human and when: nothing explicit in the old text except "stay in dialogue". The current text: lead with the outcome and anything they must decide, detail only if it changes what they would do; ask questions and run interviews in the main session; after friction, ask what would have made it easier and OFFER the fix (every change to its own setup starts as an offer).
- What it refuses to do itself: any work (it only coordinates).
- Context reset: the old text has no answer (it relies on one long session). The current text answers with the dated wiki: `index.md` plus one page per topic, claims dated and tied to a commit, never "currently", old claims marked superseded not deleted, ingest / query before briefing / lint. It also runs `retro` on about 1 in 5 subagent sessions (those that went wrong first) and acts on the findings itself.

## 3. What it assumes that is not true here
- "Fresh context agents of any kind": we may spawn only our own `.claude/agents/` with a tool list, on opus/sonnet/haiku with an effort (hook refuses otherwise). Pocock names no agent types.
- It pushes ALL work out, including reading. Here the lead also judges screens by eye, runs the owner board, merges. The lead must keep those.
- "Issue tracker where available" and `/setup-matt-pocock-skills`, `to-spec`, `to-tickets`, `implement-spec`, `tdd`, `code-review`: we do not have these skills; we have GitHub Issues and one PR per issue (`docs/dev/running-the-work.md`), `just brief` / `just handover`. Do not vendor his dependencies.
- It lets the environment-improvement mandate run on EVERY user message and "FIRST". For us the owner is not an engineer and wants little; improvement should be done by the `correct` skill after a real mistake, as a check with a recorded break (`docs/claude-architecture.md`, "Adding a check": no growing allowlists, no check without a proof). His lint-rule / CODING_STANDARDS advice would add instruction text; our `context_budget` check holds instruction size down.
- "Access to the browser, production logs, test databases": here the owner's accounts (Vercel, Neon, Redis) are off limits; subagents get no connectors.
- Its human-facing talk is "relay the result" in his sense; here it must be "big pictures, little words" on the private board, cards with a default, with before/after pictures before any visible merge.
- Wiki: it says "look for a shared wiki, else agree a location". We already have `docs/dev/status.md`, `owner-feedback.md`, `owner-board.md`; a new wiki would be a duplicate. And a public repo: a dated history wiki must not hold owner private words or secrets.
- Memory by context only (old text): ours is lost at compaction; the lead-state mechanism being built fixes that.
- Schedules (he dropped them): we have `live-watch.yml`; no need.
- "Every change to your own setup is an offer": here the lead may change `.claude/` itself through a normal PR; but must keep `docs/claude-architecture.md` in the same commit.

## 4. Mapping (based on the OWNER's variant)
| Part of the variant | Verdict | How / where |
|---|---|---|
| "You are a chief of staff ... DRI ... long session, tribal knowledge" | Adapt | Keep the DRI line and "think long term". Tribal knowledge must go to files (lead state), not just the session. |
| Two tracks: tactical and strategic | Keep, adapt | Strategic = `correct` skill and `docs/claude-architecture.md` "Adding a check", done after a real mistake, not on every message. |
| All work in subagents, protect context | Adapt | Keep. Exceptions: judging screens by eye, the board, merging, talking to the owner. Subagents only from `.claude/agents/`; small jobs to `worker`; lookups to `researcher`. |
| Background agents so you can talk with the user | Keep | Matches "The waiting rule" (`run_in_background`, no polling) in `running-the-work.md`. |
| Fresh context for every subagent | We already have it | `running-the-work.md` "Who does what" and "Lean helpers": no forks, fresh agent each step. A hook enforces it (`runner.py`). |
| Sparse communication, context pointers | We already have it | "A brief points at files and stays short"; `just brief <thing>` is the pointer. |
| Procedures: spec, tickets, tracker, validate, decisions | Adapt | Ours: GitHub issue per piece, PR "Closes #N", `docs/specs/`, `docs/dev/status.md`. Drop the generic list; point at the existing flow ("The shape of a piece"). |
| Strategic view: "FIRST consider how environment may be improved" | Adapt | Not "first" and not "every message". After a mistake or friction: `correct`. Say "offer first" only if it costs the owner something. |
| Pit of success: constrained APIs, lint rules, CODING_STANDARDS | We already have it | Guardrails, `tool/*` checks, `CLAUDE.md` rules, reviewers. Keep one line as the aim. |
| Data sources: logs, test DB, browser and screenshots | We already have most | `just screens`, `eyes`, contact sheets, Postgres per worktree. Add: never the owner's Vercel/Neon/Redis. |
| "No workarounds": fix the convention before the feature | Keep | Same as CLAUDE.md "Fix the cause as a mechanism, not the instance". |
| "Be relentless... every message an excuse" | Drop or soften | Fights "write plainly and briefly" and context budget. Replace with: after each owner message, note any lasting direction in `standing.md`. |
| Schedules (owner already removed) | Drop | We have `live-watch.yml`. |
| Pocock current: wiki (index + pages, dated, commit-cited) | Adapt | Our wiki IS `standing.md` + `state.md` + `docs/dev/` files. Keep his rule: date every claim, mark old claims superseded. Not a new folder. |
| Pocock current: relay lead with outcome and decision needed | Adapt | To the board: card, picture first, default shown. |
| Pocock current: retro on 1 in 5 subagent sessions | Adapt | Our `correct` skill on reviews' must-fix items and red runs, not a sample. |
| Pocock current: after friction ask "what would have made it easier" and offer | Keep, adapt | Offer to the owner only when it changes what players or the owner see; otherwise just do it as a PR. |
| Dependencies: `retro`, `to-spec`, `to-tickets`, `implement-spec`, `writing-for-agents` | Drop | Not ours; our equivalents above. (They are MIT too if wanted, but they assume his tracker setup.) |
| Front-matter, `agents/openai.yaml` | Drop (Codex file); front-matter adapt | Our skill would need our own front-matter; skills here are measured by `tool/skills.py` and `context_budget`. |

## 5. What ours should add that his lacks
1. A lead-state section: on start read `.claude/lead/standing.md` (owner's lasting directions) and `.claude/lead/state.md` (what is in flight); update `state.md` at every hand-out and every merge; after a compaction the re-injected files are the truth. Fix stale reminders at once. `tool/lead_mode.py on`. (He has no file, only a wiki in current text.)
2. The owner board rules: every card is plain words and pictures; a decision card shows the default; visible work gets before/after pictures on the board BEFORE merge; answered/decided/done records kept.
3. Merge powers and limits: lead may squash/auto-merge once every GitHub check is green; never on red; nothing visible merges before pictures are on the board; builders never continue on a squashed branch.
4. Spawn rules: only `.claude/agents/`, model opus/sonnet/haiku with effort, no fork, no `mcp__` or `Skill` in an agent's tools; which agent for which job (haiku only for checked work).
5. Builder start and end: `just brief <thing>` first, `just handover <file>` last; reviewer gets the handover file, not the builder's conclusions; reviewers must give rerunnable evidence; the lead checks fixes against the list.
6. Hands-off list: owner's Vercel, Neon, Redis; the owner's connectors; the antialgorithm repo; never push to `live-server`/`live-app`. The repo is public, so nothing private in `.claude/lead/` committed (the files are untracked on purpose; say so).
7. Hard-won limits already in `running-the-work.md` to point at, not copy: the waiting rule, the heavy queue, size a piece to about 150 calls, fresh agent per step.
8. Owner voice: "big pictures and little words"; decide and carry on; ask only what the owner alone can answer, with a default.
9. A "reset test": the first thing after compaction is to read the two lead files, then the board, then `git status` and open PRs, and say what is in flight in two lines.
10. A way to say no: Pocock has the agent refuse nothing but work; ours should also refuse to do a builder's work itself even when it is small, except exact bookkeeping (`worker`), and refuse to merge on a red or pending check.

## Sources
- https://github.com/mattpocock/skills (SKILL.md, README of in-progress, LICENSE, CHANGELOG, `.changeset/chief-of-staff-*.md`, git history)
- Third-party listings only for context (not relied on): https://enterprisedna.co/directories/skills/chief-of-staff , https://tessl.io/registry/skills/github/vinvcn/mattpocock-skills-zh-CN/chief-of-staff
- Our repo: /home/user/midnight-village/CLAUDE.md, docs/dev/running-the-work.md, docs/claude-architecture.md, docs/dev/owner-board.md, .claude/agents/, .claude/skills/. `.claude/lead/` does not exist yet.

## Open
- The origin of the owner's "Procedures" section and "persistent artifacts" wording: not in his repo history, source not found.
- Where his original (Oct) text was first posted outside GitHub (X, aihero.dev): not found by search.
- Whether the owner wants the old era or the new wiki era: I based the table on the old era (his paste) and marked the new era's parts separately.
