# claude-ready (github.com/shifulegend/claude-ready): what Midnight Village should lift

Read in full from a shallow clone (then unshallowed) at commit 93d2354, 15 files, 936 lines.
Paths below are in their repo unless they start with our folders. Nothing from it was run.

## 1. What it is, prose against mechanism, trust

- One manual Claude Code skill, `/claude-ready` (skills/claude-ready/SKILL.md, 53 lines), that reads a
  repo, prints a "Gap Report", asks 3 to 5 questions, then writes CLAUDE.md, `.claude/rules/*.md`
  and `.claude/settings.json` (permissions and hooks) for that repo.
- Plus two settings templates (Node, Python), a 16-line CLAUDE.md template, one rules example, a cheat
  sheet of Claude Code shortcuts and prompts, and an `evals/evals.json` of six scenarios.
- Prose against mechanism: the product is a 53-line prompt. The working code is
  scripts/install.sh (149 lines: copies or links that one file) and scripts/validate.sh (201 lines:
  checks this repo's own JSON, frontmatter, line counts and links). Nothing runs in a target repo
  except what an agent writes from the prompt. evals/evals.json names fixtures ("ts-node-repo",
  evals.json:8) that do not exist and has no runner: the "tests" are prose.
- Its facts about Claude Code check out against code.claude.com/docs/en/commands: `/verify`,
  `/run-skill-generator`, `/doctor prompt-audit`, `/context all`, `/ship`, `/steward` all exist.
  I could not confirm the reserved names "synced" and "ship-local" (README.md:124).
- Trust: created and finished in about 85 minutes on 29 November 2026 (five commits, 02:01 to 03:26
  +0530); three of the five commits are by "Scarlett <scarlett@openclaw.ai>", an AI agent identity,
  one titled "Update contents from latest claude-ready.zip" (commit 241606a). 28 stars, 3 forks,
  0 watching within hours, 14 topics including the typo "claude-cod" (github.com page): promotion,
  not a track record. Nothing phones home (no curl, wget or URLs in the scripts); the skill runs
  only `git status` and `ls` locally when invoked (SKILL.md:8-10); the templates ask for no broad
  permissions. Safe to read; nothing in it is proven in use. README.md:20 still says
  `git clone <your-repo-url>/claude-ready.git`.

## 2. Every distinct idea

| # | Idea | Where (their repo) | We have it? | Would it have caught one of OUR faults? |
|---|---|---|---|---|
| 1 | Confirm a change by running the app and watching it, not by tests; record the launch recipe once so every agent follows it (Claude Code's bundled `/verify`, `/run-skill-generator`) | README.md:104 "run `/verify` to record `.claude/skills/verify/SKILL.md`"; SKILL.md:53 | Partly: `just phone-frames` already plays whole games with a headless Chrome phone and three bots, screenshots included (`tool/phone_frames/run.sh`, `tool/phone_frames/script.py`), but no builder step uses it to look at its change; `just handover` draws stills only (`tool/handover.py:31-33`); docs/dev/status.md:73 still lists "Play one whole game in Chrome" as owner-only | Yes, the one that matters: nobody playing before the owner. Likely too: the face flashing during a card flight and the end board's empty sky (both are seen in motion or after a whole game, not in a settled still) |
| 2 | On edit, only format; lint and fix later in the Stop hook | templates/settings.python.json:48 (`ruff format` only), :58 (`ruff check .` in Stop) | No: ours runs `ruff check --fix` on every edit (`.claude/hooks/post-edit-format.sh:24`) | Yes, a small one: docs/dev/status.md:39 "format-on-edit strips `# noqa` comments". Likely cause: `RUF` is selected (`backend/ruff.toml:30`), so RUF100 (unused noqa) is auto-fixed mid-edit, before the line the noqa is for is finished |
| 3 | CLAUDE.md holds only what cannot be read from the code; under 80 lines, cap 200 | SKILL.md:13, :22, :37; templates/CLAUDE.md:1 | Yes for the size (`CLAUDE.md` 73 lines, `tool/context_budget.py`); no for the cut rule: status.md:54 says the instruction text is 45k tokens over budget | Only tidier, unless it is used to cut the 45k (then: less read, less drift; weak link to the lead drifting) |
| 4 | Audit the instructions for conflicts and outdated lines with the bundled `/doctor prompt-audit`; check load with `/context all` | README.md:95-102; SKILL.md:51-52 | Partly: links and paths are checked (`tool/check_instruction_links.py`), token size is held; nothing looks for two instructions that disagree | Possibly the lead drifting (contradictory instructions are where drift starts); unproven |
| 5 | Path-scoped `.claude/rules/<area>.md` that load only when matching files are touched | SKILL.md:39; templates/rules/api.md:1-5 | Partly: `backend/CLAUDE.md`, `frontend/CLAUDE.md`, and `just brief` (tool/brief.py) | Only tidier; `just brief` is the better form (copied from sources) |
| 6 | Permissions allow / ask / deny in settings; deny reading `.env` and `secrets/` | templates/settings.json:2-39; SKILL.md:41-43; SECURITY.md:9 | No (our `.claude/settings.json` has hooks only); git is guarded by `.claude/hooks/git_guard.py` | No fault of ours |
| 7 | Allow-list hygiene: no `npx *`/`sudo *` wrappers, space before trailing `*` | README.md:131-136; scripts/validate.sh:26-28, :70-78 | Not applicable (no allow list) | No |
| 8 | Stop hook that runs the checks, guarded by `stop_hook_active`, errors to stderr, exit 2 | templates/settings.json:53-62; SKILL.md:46 | Yes, better: `.claude/hooks/verify-done.sh:15-18` (routed by block, cached by content hash) | No (already have) |
| 9 | Format-on-edit hook | templates/settings*.json:42-51 | Yes: `.claude/hooks/post-edit-format.sh` | See row 2 |
| 10 | PreToolUse hook that blocks edits to generated or protected folders | SKILL.md:45 | Partly: generated docs are checked after the fact (`tool/gen_docs.py`), migrations by `backend/tests/test_migrations.py` and `just previous-build-check` | No fault of ours named |
| 11 | Name a "legacy, do not copy" folder in CLAUDE.md | SKILL.md:28; templates/CLAUDE.md:12 | Our version is to delete it: "Remove the plain look" (status.md:28) | Only tidier; deleting beats warning |
| 12 | Gitignore `CLAUDE.local.md` and `.claude/settings.local.json` | SKILL.md:29, :38; .gitignore:1-3 | No (`git check-ignore` finds neither in our repo) | No fault seen; tidier |
| 13 | Read-only discovery, Gap Report, 3 to 5 questions, STOP for approval before writing | SKILL.md:15-33 | No, on purpose ("Decide and carry on", CLAUDE.md) | No |
| 14 | Merge into existing config, never clobber | SKILL.md:36; evals.json:46-57 | Not applicable | No |
| 15 | Fastest feedback loop: exact single-file test, typecheck, lint commands | SKILL.md:23, :37 | Yes: `just piece-check` (tool/piece_check.py) | No (already have) |
| 16 | Manual-only skill (`disable-model-invocation: true`) keeps its description out of context | SKILL.md:4; CONTRIBUTING.md:7 | No: `.claude/skills/correct/SKILL.md`, `no-comments/SKILL.md` lack it | No; and it would block the lead from calling them (docs: Claude Code blocks the call unless the user typed it) |
| 17 | Behaviour evals of the skill: multi-turn scenarios with assertions | evals/evals.json | Our form is real: `just prove-guards` re-runs recorded breaks | No; theirs has no runner and no fixtures |
| 18 | Validator for the config repo itself: JSON, frontmatter, `sh -n` on hook commands, known hook events, links, installer smoke test with spaces in path | scripts/validate.sh:29-33, :84-103, :164-177, :187-201 | Mostly: `test_checkout_whole.py` (shell scripts parse), `tool/check_instruction_links.py`, `tool/skills.py`; not `sh -n` on the inline commands in settings.json | Tidier only |
| 19 | "Claude keeps ignoring a rule: move it to a hook or `permissions.deny`" | README.md:129 | Yes, that is our way ("Adding a check", docs/claude-architecture.md:160-169) | No (already have) |
| 20 | Headless `claude -p` always with `--max-turns` and `--max-budget-usd` | playbooks/cheatsheet.md:41-56 | No | Not our fault class |
| 21 | Parallel sessions with `--worktree` | playbooks/cheatsheet.md:58-70 | Yes (about 80 worktrees, status.md:57) | No |
| 22 | Prompt patterns: spec interview by multiple-choice questions; plan then wait; failing test first; screenshot and iterate to match a mock | playbooks/cheatsheet.md:32-36 | Yes for failing test (`.claude/skills/correct`) and pictures (`just handover` contact sheets, `eyes` agent); no for interviews, on purpose | No |
| 23 | `/sandbox` for OS-level blocking; hooks run outside it with full privileges | SECURITY.md:9-10; README.md:136 | No | No |
| 24 | Do not write skills for workflows Claude Code already bundles | CONTRIBUTING.md:11 | We do the opposite where the game needs it (`just handover`) | See section 5 |

## 3. Lift (ranked; built as our own)

1. **Play the change before anyone hands it over** (row 1). Build: a repo-root
   `.claude/skills/verify/SKILL.md` of our own (Claude Code reads a root `verify` skill in place of its
   bundled one, so no agent re-discovers or writes its own) whose single step is
   `just phone-frames --moments <the moments the change reaches>`, and a step in `tool/handover.py`
   that, when the app changed, runs that and puts the played frames of those moments, main beside the
   change, on the contact sheet (`frontend/tool/handover_sheet.py`). Moments come from
   `tool/phone_frames/script.py` (already a registry), not a list kept by hand. Cost: medium (wiring
   exists; a game is about 4 minutes and takes the heavy queue, `justfile` "phone-frames"). Stops:
   nobody playing before the owner; likely the face flashing during a card flight and the end board's
   empty sky. It also takes "play one whole game in Chrome" off the owner's list as far as seeing the
   game goes (the live speed report still needs real phones; do not feed it bot games).
2. **Format only on edit** (row 2). Build: delete line 24 (`ruff check --fix`) from
   `.claude/hooks/post-edit-format.sh`; the commit gate and `verify-done.sh` already lint. Cost: small,
   and it removes machinery. Stops: noqa comments vanishing (status.md:39); confirm by writing a noqa
   for an unselected code and editing the file once.
3. **Cut the 45k-token overage with one rule, once** (rows 3 and 4). Build nothing new: run the bundled
   `/doctor prompt-audit` over CLAUDE.md, the briefs and the files status.md:54 names, then delete every
   line that only says what the code or a generated block already says, and every pair that disagree.
   Cost: small to medium, and it removes prose. Stops: weakly, the lead drifting as its context grows;
   honestly, mainly "too much to read".
4. **Ignore the two local files** (row 12). Add `CLAUDE.local.md` and `.claude/settings.local.json`
   to `.gitignore`. Cost: small. Stops no fault we have had; it is here only because it is one line
   and with 80 worktrees one stray `settings.local.json` would change every agent's permissions.

Nothing else is worth lifting.

## 4. Do not lift

- Approval gate with 3 to 5 questions (SKILL.md:26-33): makes the owner answer engineering questions.
- Permissions deny list for `.env`/`secrets/` (templates/settings.json:11-39): no fault of ours; adds a long list.
- Allow-list wildcard rules and their validator (validate.sh:70-78): we keep no allow list.
- Path-scoped `.claude/rules/` (templates/rules/api.md): duplicates `just brief` and the folder CLAUDE.md files.
- "Legacy, do not copy" lines (templates/CLAUDE.md:12): prose; we delete the old code instead.
- `disable-model-invocation: true` on our skills (SKILL.md:4): would block the lead from using `correct`.
- JSON evals without a runner (evals/evals.json): prose that looks like a test; `just prove-guards` is the real one.
- `sh -n` of inline hook commands and a known-events list (validate.sh:29-33, :99-101): another check for a fault we have not had.
- The cheat sheet (playbooks/cheatsheet.md): keystrokes for a human at a terminal, not for agents.
- `/sandbox` notes (SECURITY.md): not our pain.

## 5. Where it contradicts how we work

- "STOP here and wait for explicit user approval" (SKILL.md:33) against "Decide and carry on"
  (CLAUDE.md). For a one-time setup in an engineer's repo they are right; for a non-engineer owner we are.
- "Do not add custom skills for workflows Claude Code already bundles" (CONTRIBUTING.md:11) against
  "Build them as our own skills". Both hold for verify: Claude Code itself expects a project to record
  its own `.claude/skills/verify/SKILL.md`, so ours is our own and still uses the platform. For
  hand-over, we are right: no bundled `/ship` draws our screens beside main.
- Their Stop hook runs the whole typecheck or `ruff check .` at every stop (templates/settings.json:58);
  ours routes by block and skips what already passed (`.claude/hooks/verify-done.sh`). Ours is right.
- Their evals are claims without a runner (evals/evals.json); our rule is that a guard counts only when
  a recorded break proves it (docs/claude-architecture.md:104-105). Ours is right.
