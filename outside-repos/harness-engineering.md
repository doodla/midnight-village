# lopopolo/harness-engineering: what Midnight Village should lift

Read in full from a shallow clone at commit `226c8d3` ("Teach the environment to remember"):
README, AGENTS/CLAUDE/ARCHITECTURE/COPYING, all 12 thesis folders under `docs/`, both
playbooks, `evals/` (2 files), `sources/` (index, ledger, notes, Twitter index, the 13 hyperbo.la
article snapshots, ACP snapshots), the 5 Python scripts, the prettier and git configs. The
764-post JSON corpus and the 94 KB `sources.json` were read by structure and by the posts the
docs cite (21 posts pulled by id). Nothing in it was run. Their paths below are relative to
that repo; ours are relative to `/home/user/midnight-village`.

## 1. What it is

- A reading list plus essays on "harness engineering" (Ryan Lopopolo, OpenAI): keep the model
  fixed and improve the context, tools, checks and proof around it (`README.md:10-15`).
- It is meant to be pointed at by an agent working on another repo, read-only
  (`AGENTS.md:3-9`); it routes the agent to one of 12 theses (`docs/README.md`).
- Two "playbooks" (improve one job; review a repo) are its only procedures, and it admits
  neither has ever been applied end to end (`playbooks/README.md:18-20`).
- Its cases are Ryan's homelab, his blog build, a Rust crate's security advisory, a robot vacuum
  upgrade and an old Artichoke refactor (`docs/domain-modeling/homelab.md`, `.../hyperbola.md`,
  `docs/proof/rustsec.md`, `evals/artichoke-state-modeling.md`).
- Prose versus mechanism: about 49,000 words of its own prose (7,500 lines of Markdown) plus
  19,000 words of copied articles. The only code is 2,600 lines of Python (half tests) that
  check the repo's own bibliography (hashes, links, dates: `sources/scripts/validate_manifest.py`).
  No CI, no hooks, no check on any claim it makes (`ARCHITECTURE.md:60-61`: "does not need a
  build system"). For our purposes it is 100% prose. Every idea below has to be built by us.

## 2. Every distinct idea

"Have": yes / partly / no, with our file. "Catches": which of our real faults it would have
caught or prevented, or "tidier".

| # | Idea, in one line | Where (their repo) | Have? | Catches |
|---|---|---|---|---|
| 1 | Write down the product's critical journeys; QA agents boot the app, play them and check they still work, so the owner's smoke test becomes a suite | `docs/proof/README.md:13-20` ("QA agents could then boot the app, exercise those journeys") | partly: `just test-harness` replays reference games (widget tree), `just phone-frames` plays a whole game in Chrome at 412x915 but only times it ("reported, never failing", `tool/phone_frames/phone_frames.py`); `tool/deployed_check.py` plays live only through the API. Nobody looks at a whole game | yes: nobody playing before the owner; images gone on live 08 Talk at 412 ("All our checks. How is shit breaking", `docs/dev/owner-feedback.md`); end board empty sky after #229 (a merge) |
| 2 | The change carries its proof: tests run, screenshots or a video of it working, before review | `docs/proof/README.md:136-159`; `sources/raw/hyperbola/production-function-changed.mdx` ("a screenshot or video of the feature working") | partly: `just handover` draws still states at 412x915 and 360x640 (`tool/handover_pictures.py:15`); no motion | yes for motion faults: face flashing during the card flight, clock jumping, 01 jumping as it settles ("Looks noob"), 12 End jumping on its second frame (`docs/dev/status.md:13`) |
| 3 | Use the structured view and the rendered pixels together | `docs/proof/README.md:89-93, 117-124` | yes: screens sweep reads overflow and reading floor, plus pictures | tidier |
| 4 | A workbench that renders real components in the shipping surface for a designer | `docs/proof/README.md:95-103` | yes: `just screens`, contact sheets | tidier |
| 5 | Plant "flags" (CTF) behind real UI flows; the agent refines its own skill until it captures them reliably | `docs/proof/README.md:196-201`; post 2047052450604212728 | no | partly: a "play to the end board and name the winner" flag would show a tap read as a hold (#220) or a stuck screen; costly on a Flutter canvas |
| 6 | Objective graders (accessibility standards, ground-truth interpreters); the hard part is an unhackable grader | `docs/proof/README.md:184-215` | partly: reading floor in the sweep | partly: #13 small-phone text too small |
| 7 | Keep owner-found hard cases as repeatable local trials | `docs/proof/README.md:209-211` ("hard cases from their own work") | partly: each hit becomes a new check via `.claude/skills/correct/SKILL.md` | yes, if the trial is a replay in the owner's conditions (see lift 2) |
| 8 | Say what the evidence did not establish | `docs/proof/README.md:235-249` | yes: hand-overs say "Not proven: a real phone" (#230's message) | tidier |
| 9 | Deploy the artifact you tested; canary; verify after deploy; keep rollback | `docs/proof/release-integrity.md` | yes: `tool/promote_live.py`, `tool/deployed_check.py`, `just revert-release` | tidier |
| 10 | Wide freedom where effects are reversible, narrow gates where not | `docs/authority/README.md:9-31` | yes: `.claude/hooks/git_guard.py`, the wall | tidier |
| 11 | Credentials never in the agent's context; a sidecar holds them | `docs/authority/README.md:33-74` | partly: subagents get no connectors (`docs/claude-architecture.md`, "Guardrails") | tidier |
| 12 | "Merge" means the protected path, never a bypass | `docs/authority/README.md:113-124`; `docs/whole-job/README.md:236-242` | yes: ruleset, nobody bypassing | tidier |
| 13 | Give one agent the whole job; one main thread; subagents only for independent evidence | `docs/whole-job/README.md:141-170` | no, on purpose: fresh agent per step (`docs/dev/running-the-work.md:85-87`) | the missing owner of "the whole game" is our gap (see section 5) |
| 14 | Lazy prompt, high bar: "prove impact or exploitability for anything you report" | `docs/proof/rustsec.md`; `sources/raw/hyperbola/lazy-prompt-rustsec.mdx` | partly: a reviewer's must-fix needs evidence (`.claude/agents/frontend-code-reviewer.md`) | yes as "prove the fault in the owner's conditions" (lift 2) |
| 15 | A safeguard must not block the outcome it serves (push-PR skill refused an early PR) | `docs/whole-job/README.md:54-59` | partly | tidier |
| 16 | Keep the user's message to outcome and bar; let reads and failing checks bring the detail when needed | `docs/whole-job/README.md:63-102`; `docs/just-in-time-context/README.md:213-243` | yes: `just brief`, checks print `Fix:` | tidier |
| 17 | Root guide is a map; nested guides narrow the route | `docs/just-in-time-context/README.md:186-211`; `docs/lineage/README.md:12-34` | yes: `CLAUDE.md`, `just brief` | tidier |
| 18 | A context-curator sidecar repo per goal, with staged publication | `docs/just-in-time-context/README.md:56-184`; `docs/last-mile-deployment/README.md:116-197` | no | tidier; does not fit |
| 19 | Test a written guide in a fresh session; a document's presence proves only that it was written | `docs/just-in-time-context/README.md:328-330`; post 2048944585486012775 | no: `tool/context_budget.py` counts tokens, nothing tests that a rule changes behaviour | tidier (would cut text, not catch faults) |
| 20 | Ablation: remove a rule or tool and see whether results get worse | `docs/lineage/README.md:286-289`; post 2049145174790725654 | no | removes machinery; catches nothing |
| 21 | Quiet success, failure-only output, true exit status, errors name the repair | `docs/tool-legibility/README.md:56-88` | yes: #226, the "Fix:" rule | tidier |
| 22 | Smallest tool that closes the job; familiar CLIs over new protocols | `docs/tool-legibility/README.md:90-106` | yes: `just` recipes | tidier |
| 23 | MLD: agents note Mistakes, Learnings, Desires; the builder corroborates; never fed back raw | `docs/feedback/mld.md` | no (the hand-over file is the nearest) | tidier |
| 24 | Recover the failure class behind a correction; search for siblings | `docs/feedback/README.md:59-88` | yes: `correct` step 1, "name the promise" | already ours |
| 25 | Put each lesson in the smallest durable owner; types and one owner before checks | `docs/feedback/README.md:101-124` | yes: `correct` step 3, "make it impossible first" | already ours |
| 26 | Remove downstream checks once a stronger owner makes them redundant; checks consolidate as knowledge grows | `docs/feedback/README.md:126-128, 207-211`; `playbooks/repository-review.md:177-181` | no: "Adding a check" admits; nothing retires | removes machinery (owner pain: every fault met with more machinery) |
| 27 | Golden principles plus recurring background clean-up PRs | `docs/feedback/README.md:130-216`; `docs/continuous-maintenance/README.md:225-265` | partly: `just tidy`; unused code is only listed (`docs/dev/status.md:55`) | tidier |
| 28 | Reviewers bias to merge, surface only material findings; author may fix, defer or push back | `docs/feedback/README.md:288-301`; `what-does-it-mean-to-do-a-good-job.mdx` | yes: must / should / consider, "fix first needs evidence" | already ours |
| 29 | Painted door: full UI over a no-op backend to learn if it is wanted | `docs/feedback/README.md:303-315` | partly: mocks on branches for the owner to pick | tidier |
| 30 | Blessed work is dense; distil a spec from a good implementation and test it by reimplementation | `docs/feedback/README.md:337-356`; `code-is-not-the-artifact.mdx` | no | tidier; does not fit |
| 31 | "Slop" means missing quality bar and missing merge gates; write a lint for 5 slop patterns at 100% coverage | `docs/feedback/README.md:49-57`; post 2062259570756505848 | partly: `no-comments` skill, admission rule | tidier |
| 32 | One concept, one owner; make all the code the same; no two eras in the tree | `docs/domain-modeling/README.md:114-186` | partly: one ClockBanner (#229), one server clock (#214); two eras remain (`Dress.plain`, `docs/dev/status.md:28`) | yes, after the fact: clocks "all different styles and widths" and the clock jumping were both cured by one owner |
| 33 | Finish a migration in one go and add a ratchet | `docs/domain-modeling/README.md:188-223` | partly: file-size and context ratchets; the plain look not removed | prevents the next two-styles fault |
| 34 | Parse at the boundary; branded ids; durations as typed values | `docs/domain-modeling/README.md:225-244` | partly | maybe the clock (phone time mixed with server time, #216); not shown |
| 35 | Lints explain their rule and fix; positive and negative fixtures | `docs/domain-modeling/homelab.md:162-186` | yes: admission rule, `just prove-guards` (stronger) | already ours |
| 36 | Current state is data, policy is code; checks parse the canonical file | `docs/domain-modeling/homelab.md:188-221` | yes: `tool/gen_docs.py`, cases taken from code | already ours |
| 37 | A risky operation as a state machine of separate commands, each with its own authority | `docs/domain-modeling/homelab.md:317-363` | yes for releases; game phases have no transition table (`docs/dev/status.md:45`) | tidier |
| 38 | Scheduled jobs are a one-line prompt pointing at a versioned runbook in the repo | `docs/continuous-maintenance/README.md:76-126`; `robot-vacuum-canary-tailscale.mdx` | partly: `live-watch.yml` every 6 h; no agent loop ("No other cloud sessions", `docs/dev/running-the-work.md:39-41`) | tidier |
| 39 | A report-only freshness role compares docs with the files that define behaviour | `docs/domain-modeling/homelab.md:66-86` | partly: "(unchecked)" marks in `docs/dev/status.md`, link check | tidier |
| 40 | A code red should leave a maintained loop for the invariant it found | `docs/continuous-maintenance/README.md:30-58` | yes in effect: every hit leaves a check | this is how our machinery grows |
| 41 | Read the session logs and the owner's repeated corrections; "never give the same feedback twice" | `playbooks/repository-review.md:75-96`; posts 2047728449574650183, 2054011131572990266 | partly: `docs/dev/owner-feedback.md` keeps them; nobody asks why each got past | yes indirectly (lift 5) |
| 42 | Findings name why existing proof did not catch it, and what to remove after the fix | `playbooks/repository-review.md:227-235` | no | yes indirectly (lift 5) |
| 43 | Improve one job: baseline, earliest failed hand-off, smallest change, fresh rerun, then retain / revise / remove | `playbooks/improve-harness.md` | partly: `correct` proves a check on the original mistake; no "remove" verdict | removes machinery |
| 44 | Four clocks; count the human's minutes, including smoke testing | `docs/effectiveness/README.md:44-130` | partly: fast gate, heavy queue; the owner's minutes are not counted | tidier |
| 45 | Sub-minute inner loop as a bound for the worker | `docs/fixed-worker/README.md:104-122` | yes: `just piece-check`, commit gate in seconds | tidier |
| 46 | Hold the worker fixed; requalify on a model change; retire scaffolding it has absorbed | `docs/fixed-worker/README.md` | no | tidier |
| 47 | Throw away a large exploratory diff, keep the map it revealed | `docs/effectiveness/README.md:181-198` | no | tidier; does not fit |
| 48 | Fixed-worker A/B evaluations, condition-blind grading, future-regret probes | `evals/README.md`; `evals/artichoke-state-modeling.md` | no | does not fit |
| 49 | Dependency ownership records, trust classes, cooling-off periods | `docs/durable-systems/dependency-ownership.md` | no | tidier |
| 50 | A PR carries the prompt that produced it | `code-is-not-the-artifact.mdx` | partly: the hand-over file | tidier |
| 51 | 100% coverage and "turn lints up to 11, code is free" | `harness-engineering-the-blog-build.mdx`; `production-function-changed.mdx` | no: 80% (`CLAUDE.md:62`) | more machinery; see section 5 |
| 52 | Spend tokens in CI: LLM review of docs on every PR | post 2074005336244322706 | no | more machinery |
| 53 | Post-merge review for agent PRs | post 2037291250072932493 | no: pictures before merge (`docs/dev/running-the-work.md:20`) | see section 5 |
| 54 | "Once done, anticipate everything I will give you feedback on and fix it" | post 2054223594180563268 | partly: the two critics, `player-experience` | tidier |
| 55 | Paved lane for technical non-engineers | `coding-agents-for-technical-non-engineers.mdx` | n/a: our owner does not code | does not fit |

## 3. Lift (ranked)

1. **Play the merged game on the owner's phone before he does.** After each merge, the
   coordinating session runs one whole game on the release web build at 412x915 (the owner's
   Pixel), bots filling the table, and saves one frame per moment plus short bursts at the moments
   that move (deal and card flight, a clock for five seconds, the end board's first second, the
   first load of 01). It writes one contact strip of the whole game; `eyes` reads that one strip
   and writes what a player would hit to `docs/dev/owner-board.md` before the owner plays.
   Build: a `--film <dir>` mode in `tool/phone_frames/phone_frames.py` and `moments.py` (they
   already drive this game and already grab screencast frames, `tool/phone_frames/page_probe.py:115`,
   but keep them only to time taps), a strip made by `frontend/tool/handover_sheet.py`, a recipe
   `just play-through`, and one line in `docs/dev/running-the-work.md` saying it runs after every
   merge. Not a required check, nothing fails on its own: an agent looks, as the owner does.
   Optionally the same against the live app after promotion (`tool/phone_frames/live_rtt.py` is
   the start). Cost: medium. Stops: nobody playing before the owner; images gone on live 08 Talk
   at 412; the end board's empty sky after #229 (a fault only the merged tree had); the clock
   jumping (the owner found it in a recording; a five-second burst of the clock shows it). Source:
   `docs/proof/README.md:13-20` and `:136-159`; post 2074206094772322471.

2. **An owner hit becomes a moment in that play-through, not a new check.** Change
   `.claude/skills/correct/SKILL.md`: for a hit from `docs/dev/owner-feedback.md`, first replay it
   in the owner's conditions (release build, his width, a real server, `just phone-frames
   --moments`); if the play-through can show it, the fix adds the moment to
   `tool/phone_frames/script.py` and stops there. A separate check only when a moment cannot show
   it. Cost: small once lift 1 exists. Stops: the pattern "every fault answered with more
   machinery" (#220 and #230 each added a new guard and break), and "all our checks" passing while
   live is broken, because the trial runs where it broke. Source: `docs/proof/README.md:209-211`,
   `docs/proof/rustsec.md` ("prove impact").

3. **Motion in the hand-over, not only still states.** For a change that touches a
   transition, `tool/handover_pictures.py` also draws a short frame strip of it (this change beside
   main), using what `frontend/test_screens/card_turn_frames_test.dart` (`just card-frames`) already
   does for the card turn. Cost: small to medium. Stops: the face flashing during the card flight,
   01 jumping as it settles, 12 End jumping on its second frame; all invisible in a settled still.
   Source: `docs/proof/README.md:136-141` (video as the compressed proof);
   `production-function-changed.mdx`.

4. **A retire rule next to the admit rule.** Add a sixth line to "Adding a check" in
   `docs/claude-architecture.md` and to `correct`: the change that makes a mistake impossible (one
   owner, a type) deletes the checks that only guarded that mistake, and the hand-over names them.
   Add `just prove-guards --redundant` (`tool/prove_guards.py`): the guards whose recorded breaks
   are all also killed by other tests. Cost: small. Stops no fault; it is the only idea here that
   takes machinery away, and the owner's pain is that machinery only grows. Source:
   `docs/feedback/README.md:126-128, 207-211`; `playbooks/improve-harness.md:169-184`; post
   2049145174790725654.

5. **Once: ask of every owner hit why our proof missed it.** One `researcher` pass over
   `docs/dev/owner-feedback.md`: for each hit, which check ran, why it did not see it (wrong
   width, test build not release, widget tree not browser, before merge not after), and whether a
   play-through moment would have. One table on the owner's board, no code. It decides the moment
   list for lifts 1 and 2 and the deletions for lift 4. Cost: small. Stops: nothing by itself;
   aims the first four. Source: `playbooks/repository-review.md:75-96, 227-235`.

Not ranked, already decided: finish "Remove the plain look" (`docs/dev/status.md:28`). The repo's
strongest code idea, one concept one owner (`docs/domain-modeling/README.md:157-223`), is what
cured both clock faults; the remaining second look is where the next such fault lives.

## 4. Do not lift

- Context-curator sidecar repos per goal (`docs/just-in-time-context/README.md:56-184`): a second
  repo and a publication process; prose and machinery for an owner who reads neither.
- MLD files (`docs/feedback/mld.md`): more agent text, and the repo itself says self-report is
  low-trust; our owner's own words (`docs/dev/owner-feedback.md`) are the better signal.
- Fixed-worker evaluations and the Artichoke future-regret design (`evals/`): research method
  needing matched worlds and repeated runs; far past "don't overdo it".
- 100% coverage, "lints up to 11" (`harness-engineering-the-blog-build.mdx`,
  `production-function-changed.mdx`): the "shit checks" trap; our admission rule is stricter and
  better.
- LLM review of docs in CI (post 2074005336244322706): another required step on every PR, more
  cost, catches no player fault.
- A lint for five slop patterns (post 2062259570756505848): we already have the stricter route
  (`correct`, the admission rule, `no-comments`).
- The extra prompt "anticipate my feedback and fix it" (post 2054223594180563268): one more line
  of prose; the two critics and `player-experience` already do it.
- Scheduled agent loops with runbooks in `docs/automations/` (`docs/continuous-maintenance/`):
  our rule is two sessions, no other cloud sessions; lift 1 runs in the coordinating session.
- Spec distillation and "ghost libraries" (`code-is-not-the-artifact.mdx`): for products shipped
  as specs; not a party game.
- Dependency ownership records (`docs/durable-systems/dependency-ownership.md`): no fault of ours
  came from a dependency.
- CTF-flag self-improving skills (`docs/proof/README.md:196-201`), for now: an agent tapping a
  Flutter canvas by sight is hard to make reliable; lift 1 gets most of the value with a script
  and one look. Revisit if the scripted play-through misses "what do I do now" faults.
- Disposable 50,000-line probes (`docs/effectiveness/README.md:181-198`): needs an engineer to read
  the failure map.
- Ablating instructions in fresh sessions (`docs/just-in-time-context/README.md:328-330`): right in
  principle, costly to run; lift 4's mechanical version is the affordable part.

## 5. Where it contradicts how we work, and who is right

- **One agent owns the whole job** (`docs/whole-job/README.md:141-170`, "one trajectory is the
  default") against our fresh agent per step, never one resumed builder
  (`docs/dev/running-the-work.md:85-87`). For building, we are right: it is measured (pictures
  re-read, 300 to 600 calls per resumed builder), and Ryan's case rests on Codex's compaction.
  But his warning, purpose lost across hand-offs, is exactly our hole: every piece has an owner,
  the whole game has none. Lift 1 gives the whole game an owner as a step, not as an agent.
- **More checks are free** (blog build: 100% coverage; production-function: "turn the lints up to
  11") against the owner's "the trap is to avoid shit checks" and our admission rule. We are
  right, and the repo agrees with us later: "'Code is free' acquires ownership and
  proportionality" (`docs/lineage/README.md:266-289`), "Every durable control carries maintenance
  and attention cost" (`docs/durable-systems/README.md:256-259`). It contradicts itself; its
  newer position is ours.
- **Post-merge review** (post 2037291250072932493) against our pictures to the owner before a
  visible change merges (`docs/dev/running-the-work.md:20`). Split: the owner's taste picks stay
  before merge (his rule). Finding faults is better after merge, on the merged tree, because the
  #229 to #230 fault existed only there. The owner's own "merge what's built and is reasonable"
  sides with Ryan here. His call; lift 1 does not need it decided.
- **Sparse prompts, close to zero constraints** (`docs/whole-job/README.md:10-17`) against `just
  brief` printing the rules that bite. Not a real conflict: the brief is the just-in-time
  retrieval Ryan himself recommends (`docs/just-in-time-context/README.md:213-243`). But the
  repo's "a document's presence proves only that it was written" applies to our instruction text,
  45k tokens over its own limit (`docs/dev/status.md:54`): Ryan is right that we cannot tell which
  of it changes anything.

## What is left open

- Whether headless Chrome at 412x915 shows the 08 Talk images fault: it happened on live; I did
  not reproduce it. The #230 message reports the empty sky was visible in a real browser at
  411x784, which supports lift 1 for that fault.
- The cost of lift 1 assumes `phone_frames` can keep frames across whole moments; today it grabs
  them only around a measured tap (`tool/phone_frames/moments.py:197-239`). Not tried.
- The face-flash fault is named from the brief; I did not find its commit.
- Posts cited by id were read from the repo's own capture
  (`sources/twitter/lopopolo-public-x-2026.json`), not from X.
