# The play-through: build plan

A machine plays a whole game on the owner's phone size before a change merges; a play-tester
agent reads what it saw beside main and says what is wrong, with frame numbers. Written 29 Nov
2026 from origin/main 5620741, after running what exists. Numbers marked "measured" were run on
this machine (4 cores, 15 GB, the shared heavy queue); everything else is said as a plan.

The owner's words this holds to: "nobody plays the game before I do"; "You shouldn't have to
[read the strips]. Give someone a proper job around this"; "The whole point is to not merge
defects. We should find stuff before."; "pit of success for agents. Not prose. The codebase has
to help"; "We need smart tests"; "The trap is to avoid shit checks"; "Merge what's built and is
reasonable. Don't overdo it". No added waits in the game. He plays in Chrome on Android, 411.43
points wide.

## 0. What is true today (measured)

**One game of `just phone-frames`** (`--games 1`, the recipe as it is, through the heavy queue):
391 s wall from nothing, of which the release web build was about 2 minutes; peak 2.6 GB; it
holds all three heavy slots (`--alone`, for its speed numbers). Two passes: a map pass with the
app's semantics on (about 2 minutes) and the measured pass on the slowed phone (CPU 4x, 150 ms
latency, 9 Mbit/s; 166 s for the game when filmed). It produces numbers only: `pf.json` 26 kB,
`pf.md` 3.4 kB, `pf.raw.json` 204 kB, and a picture only when a step is lost. With the build
cached, a filmed game took 5 min 09 s (330 s with the queue's wait) and kept 430 frames, 19 MB.

What it plays today, and what that misses (from `tool/phone_frames/script.py`):
- the phone is 412 wide, not 411.43 (`phone_frames.py:135`): fault (a) does not show at 412;
- the deck has 6 kinds of role (`script.py:27-34`): fault (a) needs more than 6 piles;
- the phone is the Drunk, the Troublemaker or a Villager, never the Seer: fault (g) cannot show;
- 4 seats, 3 bots, one guest leg that stops at the join screen (the guest's Join is not played,
  `script.py:59-64`).

**Can it keep frames during a movement?** Yes, and it already receives them: every `wait`,
`event`, `tap` and `cold` moment runs Chrome's screencast from before the trigger until the
screen is still (moments.py:197-204, 223-239, 289-302, 385-390), then throws the frames away
when the next moment starts (`self.shots = []`, page_probe.py:226). The lead was told frames are
kept only around a measured tap: in fact every timed moment is screencast; nothing is kept.
Only the moments at rest (`run.rest`) have no frames. A scratch wrapper that only kept them (no
repo edit) gave a whole game as 430 numbered frames.

How many frames a second, measured (headless Chrome, SwiftShader WebGL, 411 or 412 wide):

| Way | CPU 4x (the tool's phone) | CPU 1x |
|---|---|---|
| Screencast during the game's taps and transitions | 2 to 5 a second (median gap 165 to 440 ms) | 3 to 8 a second (median gap 100 to 390 ms) |
| Screencast, first 10 s of a cold load of 01 | 3.8 a second (the app drew 25 frames) | 4.8 a second (29 app frames) |
| `page.screenshot` in a loop, page at rest | 22 a second (CSS size), 10 (device size) | 36.5 a second |
| Virtual time (`Emulation.setVirtualTimePolicy`, 16 ms steps) | does not work: with time paused the screenshot never returns (timeout at the first step) | same |
| The design session's slowed clock (rAF time divided by 24, screencast) | the deal's 500 ms slide (`Motion.scene`) came out as about 12 frames; the design session counted about 36 for a 450 ms move | not tried |

What this means:
- The limit is the drawing, not the camera: the app's own frames take 150 to 1,000 ms each in
  software WebGL, at CPU 4x and barely less at 1x (phone-frames' own "worst frame" column: 400 to
  1,170 ms on taps). The screencast catches each frame the app draws. CPU 1x does not fix it.
- So at real speed a 450 ms card flight is one or two frames (main's "04 -> night" cut straight
  from 04 to the night board between two frames 500 ms apart). Enough for a state that lasts
  (fault (d)'s bare sky stayed 1.5 s and showed in 5 frames); not enough for a 1-to-4-frame flash
  (fault (e)).
- The slowed clock (`SLOW-CLOCK-RECORDER.md`, verified here on the tree before #230): an init
  script divides the time requestAnimationFrame hands Flutter by 24 during one moment, nothing in
  the app changes. The deal's slide showed every step, with the card back arriving mid-slide. Its
  limits, verified: what loads over the network arrives 24 times "sooner" in the app's time, so
  the bare end board that a player sees for 1.5 s showed as a short stretch inside the slowed
  fade and was complete when the reveal played; the clock raced (52, 50, 48 within one slowed
  moment); Dart timers, the server and the bots run at real speed. It shows what is drawn at each
  step of a motion, never how smooth or how long anything is.
- Repeated screenshots are 5 to 10 times the screencast's rate at rest, but each forces a frame,
  so during a motion they change the timing they film. Not used.
- Rule for the film, from these numbers: every moment at real speed first (loading, arrival and
  timing faults: (c), (d)); a motion burst again under the slowed clock only for moments whose
  motion a change reaches, or that an acceptance case names ((e), the card flight).

**Would the bot game at 411 have shown (a) or (d)?** Played, not guessed. The trees before each
fix were taken whole from the history (`archive` of 9bc0a76 and 3b28b23 into the scratchpad),
built as release web apps, and played by main's tool with only the frames kept, at 411 wide:

- **(d), yes, plainly, if the frames are kept.** Tree before #230 (9bc0a76), 4 seats: the end
  board's first frame (+2.1 s after the last lock) is a dusk sky with the result as bare text,
  no banner, roof, gallows, birds or lantern; the banner comes 1.5 s later, the gallows and
  lantern 1.8 s later: five frames of it (frames 409 to 413). Main at the same moment (frame
  410) has all of it from its first frame. On the slowed phone it lasts 1.5 s, not the 600 ms
  the builder of #230 saw on an unslowed one. Today's phone-frames ran past it: it timed the
  moment, and threw the frames away.
- **(a), no, at the table phone-frames plays; yes at the owner's table.** Tree before #217
  (3b28b23), 4 seats with 7 kinds of role at 411: the talk's deck kept its pictures (four to a
  row, short names). That strip did show #217's other fault: the "Ready to vote" button left of
  the cobbles' middle (main has it centred). The pictures fault needs the owner's table, 6 seats
  and 8 kinds ("2 Werewolves", "Troublemaker", "Insomniac" in one row). At that table (scratch:
  6 seats, 9 cards, 8 kinds; main's tree, with and without the recorded break
  `talk_deck_four_to_a_row_or_words_alone`, not the old tree, to save a build) main draws the deck
  as pictures three to a row, and the break draws name-only chips on a half-empty board: the
  owner's "The images are all gone dude" exactly (scratch `strips/owner-a-talk-six-seats.png`).
  So width alone is not enough: the table matters as much (piece 2).
- Also seen on main, not judged: at 4 seats on the slowed network, 04's card is a blank dark
  panel for about 2.2 s before its back art arrives (frames 270 to 275 of the main film); branch
  `card-move` has a commit "the card back is decoded ahead" (cb78e8b). A play-through shows such
  things; whether each is a fault is the play-tester's and the spec's call.

## 1. Where it runs (the decision)

**Recommendation: a step the lead runs on the branch merged with main, before the merge, on
this machine, using one heavy slot. Its verdict is a commit status on the pull request.** Not in
every builder's `just handover`, and not (yet) a GitHub check.

The measured cost: one game is about 5 minutes of play when the build is cached and about 6.5
with a fresh release build (section 0); main's film is made once per main commit and shared, so
a pull request costs one build and one play: about 6.5 minutes, then one play-tester read.

Why not in `just handover` (every builder): builders run it several times a piece, often two or
three builders at once, each already running the harness (3 to 6 minutes here) and the goldens.
A whole game in each would add 6.5 minutes a run and, at three slots, make builders queue behind
each other's games. What a builder needs early is the motion it changed (piece 6, only for
changes that reach motion), not the whole game. And the hand-over is of the branch alone, not
the branch merged with main, which is what goes live.

Why not a GitHub check, today: the judgement is a model's, and GitHub would need the owner's API
key to run one (we do not touch his accounts); main's film for the side-by-side would cost a
second build per run or an artifact store. The filming itself could run there, and it would not
be slower: measured on main's run of 29 Nov, GitHub built the release web app and ran the web
smoke in 90 s and the whole harness in 113 s, against 199 to 374 s for the harness on this
machine (heavy history). So if the lead's queue becomes the bottleneck, piece 1's filming moves
to a GitHub job on the pull request's merge commit (which is exactly "merged with main") with
the strips as an artifact, and only the play-tester's read stays here.

Why the lead's step works as a wall: the status "Play-through" is required by the ruleset once
the trial passes (piece 4), so a pull request that skipped it cannot merge. The lead does not
read strips: the lead runs one command, gives one folder to the play-tester, posts its verdict.
What the builder sees: the play-tester's report on the pull request (fault, frames, the two
pictures), and is sent back to fix it, as with a reviewer's must-fix today.

## 2. The pieces, in build order

Each piece is one fresh builder, one pull request, about 150 calls or fewer. Pieces 1 to 4 are
the play-through; 5 to 9 follow once it has shown it catches things. Nothing blocks a merge until
piece 4's trial says the play-tester's false alarms are rare (section 4).

### Piece 1: film mode in `tool/phone_frames` (medium: about 300 lines)

What it changes:
- `tool/phone_frames/page_probe.py`: `Page` gets a `film` (a folder or None). Every screencast
  frame the tool already receives is also written there, numbered for the whole game
  (`00001.jpg`, ...), with one line per frame in `film.jsonl` (number, page time, moment name,
  kind: still or motion). Today `screencast(True)` throws the last moment's frames away
  (`self.shots = []`, page_probe.py:226); the film keeps them. The viewport width becomes a
  parameter (412 is written at phone_frames.py:135, page_probe.py:229, page_probe.py:267 and
  checks.py:105). Measured: a 411 run with 412 left in `checks.shows` lost the game at
  "Done -> 02" although the screen had arrived (the answer's box was read at the wrong scale).
- `tool/phone_frames/moments.py`: `rest` takes one still (`page.screenshot`: the moment's
  picture at rest) where today it takes nothing; `wait`, `event`, `tap` and `cold` keep their
  frames as the moment's motion burst. Near-identical frames collapse into one with a count (01's
  blinking caret sends a frame about every 0.5 s for as long as the page is open: measured).
- `tool/phone_frames/phone_frames.py`: `--film <dir>`, `--width` (411 for a film; 412 stays for
  speed numbers so `speed-verdict` keeps its history), `--cpu` as today, and `--slow-at <moments>`:
  the design session's slowed clock (`SLOW-CLOCK-RECORDER.md`: an init script divides the time
  requestAnimationFrame hands the app by 24 during those moments only; nothing in the app
  changes). A slowed burst is marked as such on every frame of the strip.
- New `tool/phone_frames/strip.py` (Pillow): one strip per game, a row per moment: the still,
  then its motion burst, each frame with its number and milliseconds since the moment began, and
  the same moment from main's film beside it (piece 3). Pages at most 1568 px on the long side
  (what a model reads without shrinking), each phone at least 390 px wide so 12-point labels
  stay legible.
- New recipe `just play-through [--table <name>] [--moments a,b]` in the root justfile (and the
  root-recipes line), through `tool/heavy.py` with ONE slot, not `--alone`: pictures do not need
  a quiet machine the way speed numbers do (its peak is 2.6 GB, one slot's share).

Done looks like: `just play-through` writes `frontend/build/play-through/<sha>/` with
`film.jsonl`, the frames, `strip-*.png` and `moments.json`; every moment of the script is in it,
or the run exits 3 naming the moment it lost (as phone-frames does today).

Proven by: acceptance case (d), with the recorded break `the_end_board_opens_without_its_art`
(tool/breaks_app.py:237) applied: the reveal's first frames show the bare sky, main's show the
board. The scratch version of this piece already showed exactly that on the tree before #230
(section 0); the builder repeats it with the break and attaches both strips.

### Piece 2: the tables and turns the owner plays (small to medium)

What it changes: `tool/phone_frames/script.py`; `phone_frames.py` (`Bots`, `Table`).
- Tables come from one list, `TABLES` in script.py, not one deck: `four` (today's: 4 seats, 6
  kinds of role) and `owners` (6 seats, 8 kinds: the table of 28 Nov, "The images are all gone
  dude"). Bots are as many as the table has seats (today three names are written in:
  `BOTS`, script.py:53, and the guests at phone_frames.py:246).
- Every role with a night turn is the phone's role in some game: today the phone is only the
  Drunk, the Troublemaker and a Villager (script.py:36-52), never the Seer, Robber, Werewolf or
  Insomniac, so fault (g) (the Seer's "or" over a name, 4 players) cannot be reached. A test in
  `.claude/guardrails/tests/` reads the roles with a turn from the server's code and fails when
  one is in no table's games, naming it: a new role cannot be forgotten.
- The table's lengths stay the table's settings (`LENGTHS`), long enough that no stage ends by
  its clock: nothing waits in the game.

- The moments follow the look-back's list (LOOKBACK.md section 2), the ones that show with no
  injection first: a cold load of 01 with frames from first paint and touches on 01 (rows 5, 6);
  the owner's table's talk deck and its button (rows 7, 8); 04 to 06 with the card held through the
  night's opening (rows 1, 2, 17, 18); every role's night board, the Seer with 4 seats (rows 10, 11);
  the clock on 04, 05, 06, 08 and 09 (row 2); the end board's first second and What happened stepped
  through (rows 12, 19); the guest leg's Join, which today is not played (script.py:59-64).
- A sixth seat joining must be a timed moment that the tool can see: in the scratch run the
  "anything changed" marker missed it on 02 and the run was lost; give each join its words (the
  count "6 of 6").

Done looks like: `just play-through --table owners` plays 6 seats and 8 roles; `--list` names
each table's moments.

Proven by: acceptance case (a): the break `talk_deck_four_to_a_row_or_words_alone`
(tool/breaks_app.py:165) at 411 on `owners`: the talk's deck is words only, main's has portraits.
And (g): `the_seers_or_on_a_name` (tool/breaks_app.py:255) on `four` with the phone as the Seer.

### Piece 3: main's film, made once (small)

What it changes: new `tool/phone_frames/base_film.py`, used by `just play-through`.
- Main's film is made once per main commit and kept (`frontend/build/play-through/main-<sha>/`),
  from a cached worktree of main, as `tool/phone_frames/speed_verdict.py:89` already makes one.
- The branch is played MERGED with main (the tree `merge-tree --write-tree origin/main HEAD`
  gives, in a second cached worktree), so what is filmed is what will be on main.

Done looks like: two branches on the same main build and play main once.

Proven by: the A/A runs of section 4 (main against main) give strips the play-tester calls clean.

### Piece 4: the play-tester (small to write; the proof is the work)

What it changes: new `.claude/agents/play-tester.md`; `docs/claude-architecture.md` (its agents
table is generated: `tool/gen_docs.py --fix`); new `tool/play_verdict.py`.

Its whole job: read one play-through's strips beside main's and say what a player would see
wrong, with frame numbers. It reads no code, judges no taste, proposes no fix.

- **Model: opus, effort high; tools `Read, Glob`** (no Bash: everything it needs is written for
  it; no edits). Why opus: the quick test found small cheap models catch a fault that is THERE
  but miss one that is MISSING unless shown the good picture beside it. Most of the owner's
  faults are "missing" (pictures gone, art not yet there, a face that should be hidden), so the
  strip always puts main beside the change, and the reader is the strongest model: one miss is a
  merged defect, one opus read per pull request is cheap. The exam (section 4) is also run with
  sonnet; if sonnet catches every planted fault with no more false alarms, the definition moves
  to sonnet. Measured, not assumed.
- **What it is given**: one folder, written by `just play-through` (the brief names only the
  folder):
  - `READ-ME-FIRST.md`: the table played, the branch's and main's commits, the moments in order
    with their screen number, which stills differ from main's, which motion bursts the change
    reaches, and the strips to open, changed ones first.
  - `rules.md`, generated, never written by hand: the bold rules of `frontend/docs/app-rules.md`,
    the numbered principles of `docs/design/feel.md` section 1, and for each screen whose pixels
    changed its spec section (first-time-play.md or end-board.md), taken by `tool/brief.py`'s own
    functions as `just brief` does. Only changed screens: one screen's brief is 17 kB (measured,
    `just brief 12`).
  - The strips: this change and main, a row per moment, frame numbers printed on every frame.
- **What it returns**: one file in a fixed shape that `tool/play_verdict.py` checks. First line
  `CLEAN` or `FAULTS: <n>`. Then per fault: the frame numbers (this change's, and main's matching
  one), the moment, what a player sees, the rule or spec line it breaks (quoted from rules.md),
  and `sure` or `unsure`. A finding with no frame number or no quoted rule is refused by
  `play_verdict.py`, which names the line: a vague worry cannot block anyone.
- **What it is not asked to judge** (the look-back: 21 of its 43 rows were never specified or
  taste, which no play-through catches): whether something looks good; whether a word is right;
  a feature nobody asked for; anything only a real phone shows (smoothness, frame rate, haptics,
  Android's back gesture); speed (`speed-verdict` does that); a fault main already had (beside
  main finds what a change did; main's own faults are piece 9's daily read). And in a burst
  filmed under the slowed clock: no smoothness or dropped frames (the slow clock hides them), no
  durations, not the clock's numbers (they race), not whether art or data arrived in time (they
  arrive 24 times "sooner" in the app's time); only what is drawn at each step of a motion. The
  real-speed burst of the same moment is the one for arrival and timing.
- **How it blocks a merge**: `tool/play_verdict.py <report> --post` sets a commit status
  "Play-through" on the pull request's head through `gh api` (statuses): success for `CLEAN`;
  failure for `FAULTS` with a `sure` finding, its first line as the description; success with
  "nothing a player sees changed" when the change reaches no app or server file (the rule
  `tool/handover_pictures.py:reached_states` already uses); `unsure` findings go to the lead in
  the file and do not fail. "Play-through" is added to the required checks of
  `docs/dev/main-ruleset.json` (with `test_workflows.py` in the same commit) only after the trial
  in section 4. Until then it is posted and read, not required.

Done looks like: the lead runs `just play-through <branch>`, gives the folder to `play-tester`,
runs `play_verdict.py --post`. The lead never opens a strip; a builder gets the report's faults
with frame numbers and the two pictures.

Proven by: the exam (section 4).

### Piece 5: injections, the worthwhile ones first (small each)

The look-back (LOOKBACK.md) found 10 faults that show only with a fault put in on purpose. Each
injection is a flag of `just play-through`, a few lines in `phone_frames.py` (a Playwright route
or an init script), proven on its own acceptance case. Build first:
1. `--held-date`: every API answer's `Date` header held for 15 s, as the live host does (fault
   (b), #214; its builder reproduced it this way with a proxy). A `page.route` that rewrites one
   header. Cheap, and it was the owner's worst-felt fault ("The timer is fucked").
2. `--clock-step`: the phone's own clock stepped +20 s and later -20 s during the talk (row 4,
   #216): an init script that offsets `Date.now` and `new Date()` from a moment the script names.
3. `--release-at 0,30,100`: the held card let go that many ms after the night opens (fault (e)).
   Only once branch `card-move` merges, and under the slowed clock (section 0: at real speed
   the 450 ms flight is one or two frames, at CPU 4x and at 1x alike).
Wait (real, rarer, more machinery; each is held today by an exhaustive model or a rule table): a
dropped socket before the deal (row 15), a second build served at play again (rows 16, 21), a
slow leave (row 30f), browser Back (row 30h).

### Piece 6: motion strips in the hand-over (small)

What it changes: `tool/handover.py`, `tool/handover_pictures.py`.
- A change that reaches a moving part gets a step "motion beside main": the play-through's
  moments whose screens the change reaches, played at real speed and again under the slowed clock
  (rAF time divided by 24: section 0), its strips listed under "Look first".
  A moving part is found by the code, not a list: a file in `frontend/lib` that uses `Motion` or
  makes an `AnimationController` (37 files today), and its importers, through the same graph
  `tool/piece_screens.py` uses for states.
- Cost, from section 0: one web build plus the moments asked for (about 1 to 3 minutes of play).
  Only changes that reach motion pay it. The builder sees the motion before handing over; the
  play-tester still judges at the lead's step.

Done looks like: a hand-over of a change to the card flight lists the flight's frames beside
main's.

Proven by: acceptance (e) on `card-move`: with `b7ff4e1`'s latch undone, the held face shows in
the burst and main's burst has no such frame.

### Piece 7: `correct` sends a fault to the play-through first (small)

What it changes: `.claude/skills/correct/SKILL.md`; `docs/claude-architecture.md` (same commit,
as every change under `.claude/`).
- A new step 2b: "Could the play-through have shown it? If so, make it a moment, a table or an
  injection in `tool/phone_frames/script.py`, bring the fault back on a throwaway branch, and
  show the play-tester catching it (its report in the reply). Write a check only when the
  play-through cannot show it, or when the check covers what one game never reaches: every
  recorded sample, every phone, every text size." The five-line reply gains
  `play-through: <the moment, or why not>`.
- "Adding a check" gains a sixth condition: the play-through cannot show it, or the check covers
  cases one game cannot reach (say which).

### Piece 8: deleting checks (small)

What it changes: `docs/claude-architecture.md` (a section "Deleting a check" beside "Adding a
check"); `tool/prove_guards.py` (`--redundant`).
- The rule: a check may go when every recorded break it kills is also killed by another guard,
  its cases are inside that guard's (say how), and it costs something measured (minutes on every
  run, or red runs that were not faults). It goes with its breaks re-pointed, in one change.
- `just prove-guards --redundant` lists guard files whose every break another guard also kills
  (each break's killers run without `-x`, so every killer is seen). It lists; it never deletes.
  Expect little: the look-back's candidates are `tool/tap_hold` (about 80%, once piece 2 plays
  its quick touches at CPU 4x on every hold part) and `web_smoke` (about 60%). The play-tester's
  catches cannot count here: a model's verdict is not a deterministic killer.

### Piece 9: a short play on the live app after each deploy (small to medium)

What it changes: `.github/workflows/deployed-check.yml` (a step after "Start, Join and a deal
heard on the live game"); `tool/phone_frames/phone_frames.py` (`--live`).
- One game: the phone in headless Chrome on the live app at 411, three bots through the public
  API as `tool/phone_frames/live_rtt.py` already does ("Perf check A", ...), roles as dealt (the
  live server is not DEBUG, so no `forced_assignment`: piece 2's script must play any role).
- It writes nothing to the speed report: an init script makes `navigator.sendBeacon` a no-op for
  `/api/observe/summary/` and a route aborts that path too (the live build switches the quiet
  recorder on: `frontend/lib/design_system/perf/field_start.dart:21-27`).
- No table players could find: the table is joined only by its code, and everyone leaves at the
  end, which closes it (as live_rtt does). It counts in "{n} at tables" for the minutes it plays,
  as the deployed check's own table does today.
- Its film is the workflow's artifact. It runs after the merge, so it cannot block; a fault opens
  or updates one issue, as `tool/main_red.py` does. The lead gives it to the play-tester beside
  the pre-merge film of the same commit: a difference is what the host did (the held `Date`, a
  file missing after a deploy). The same agent reads main's whole strip alone once a day for
  faults that were there before any change.

## 3. The demonstration for the owner

Real, not staged: three faults the owner hit or nearly hit are put back on a throwaway branch,
the play-through plays them, and the play-tester (given only the folder, not told what was put
in) has to find each. Then one clean run. The edits are the recorded breaks already in
`tool/breaks_app.py`, so each is one line and exactly the mistake that was made:

| Fault | The edit (tool/breaks_app.py) | Table, role | Where it must show |
|---|---|---|---|
| (d) the end board opens on an empty sky | `the_end_board_opens_without_its_art` (line 237): in `vote_screen.dart`, `if (mounted) EndBoardArt.warm(context);` becomes `if (!mounted) ...` | `four` | the first second of "09 -> end board reveal" |
| (a) the talk's pictures gone at 411 | `talk_deck_four_to_a_row_or_words_alone` (line 165): in `talk_square.dart`, `c >= SquareMetrics.fewestColumns` becomes `c >= columns` | `owners`, 411 wide | the still of "08 talk" |
| (g) the Seer's "or" over a name | `the_seers_or_on_a_name` (line 255): in `board_layout.dart`, `+ 2 * labelBleed` dropped | `four`, the phone as the Seer | the still of the night board |

Steps (the lead, after pieces 1 to 4):
1. Branch `demo/play-through` from main (never pushed as a pull request; deleted after).
2. For each fault alone: apply its edit (`python3 -c` with `breaks_kit.apply_edit`, as
   prove-guards does, so the edit is the recorded one), commit, `just play-through`, give the
   folder to `play-tester`, keep its report. Undo the edit.
3. One run with no edit: the report must be `CLEAN`.
4. Each fault twice (timing differs run to run); the clean run twice.

What the owner sees, on the owner's board (`docs/dev/owner-board.md`): per fault one picture:
the strip's row with main beside the planted change and the play-tester's line under it,
word for word ("frames 412-415: the end board is bare sky for 4 frames, main has the banner,
roof and lantern from its first frame; breaks: the end board opens with its art"). And the clean
run's first line. No summaries of ours between him and the frames.

Already done for this plan, with the scratch film wrapper (no play-tester yet; I read the
frames): (d) on the tree before #230 shows the bare sky for 5 frames, main does not (strips `strips/endboard-pre-d-411.png` and `strips/endboard-main-411.png` in the scratchpad's play-through folder); (a) did not show at 4 seats on the tree before #217, and at the owner's table (6 seats, 8 kinds) the recorded break shows the name-only deck where main shows pictures (`strips/owner-a-talk-six-seats.png`; (d) side by side: `strips/owner-d-end-board.png`). These two pictures are already fit for the owner's board as "what the machine saw"; what is missing is the play-tester's line under each.

## 4. Risks, and what would make it a "shit check"

**A play-tester that cries wolf.** It may block nothing until it has passed an exam, and the exam
stays, re-run whenever `play-tester.md`, `strip.py` or `rules.md`'s generator changes:
- A/A: five pairs of main against main (separate plays: the frames differ by timing, as a real
  pair would). Pass: all five `CLEAN`, or only `unsure` findings.
- Planted: the breaks (a), (d), (g) of section 3, each played twice. Pass: each caught both
  times, as `sure`, with the right moment.
- Both with opus and with sonnet; the cheaper one that passes is the model.
- Then a trial on real pull requests: the status is posted but not required for the next ten
  pull requests that reach the app. The lead marks each finding true or false in the pull
  request (one line). It becomes required when there was at most one false `sure` finding in
  ten, and no fault the owner later found that the strip showed. If it fails the trial, it stays
  a report, and the cause is fixed (the strip, the rules it is given), not the threshold.

**Flakiness.** The game itself is deterministic (forced roles, the table's own lengths, bots by
API); timing is not. Measured today: one game of `just phone-frames` ran clean on 412; my first
411 run was lost at "Done -> 02" because the tool reads its answer boxes at 412 (piece 1 fixes
the cause). A lost moment is not a fault and never fails the status: `play_verdict.py` posts
"not played: lost at <moment>" as an error the lead re-runs once; a second loss is a cause to
find, as with any red check (`docs/dev/running-the-work.md`, "The wall is GitHub").

**Run time.** One game: about 5 minutes with the build cached, 6.5 with a fresh build (measured), plus queue waits: the films for this plan waited 20 s to 10 min for slots, because other sessions share this machine's queue. Per pull request with main's film cached: one build plus
one play. Piece 1 uses one heavy slot, not all three, so two builders' hand-overs still run
beside it. If the lead's queue becomes the bottleneck, the filming moves to a GitHub job (it is
not slower there: section 0), and only the reading stays here.

**Bots that cannot reach a state.** Every moment is reached or the run says which was lost
(moments.py's `Lost`). What the bots never play is a known list the plan names rather than
hides: Android's back gesture, a real phone's graphics, real touch noise, sound, more than one
real phone at once (bots are API clients: a guest's screen is only filmed in the join leg). The
roles test of piece 2 keeps every night turn reachable.

**What would make it a shit check**, and the guard against each:
- It fails on things that are not faults (pixel noise, timing jitter): it never fails on a pixel
  difference; only a `sure` finding with a frame and a quoted rule fails it, after the trial.
- It passes while the promise breaks (a play-tester that says CLEAN to everything): the planted
  exam is re-run on every change to it.
- It grows a list of exceptions: there is none to grow; a moment that cannot be filmed is
  removed from the script, said in the strip.
- It costs every builder minutes: only the lead's step plays the whole game; the hand-over plays
  only motion that a change reaches.
- It duplicates checks that already hold every case: it does not replace them (the look-back:
  very little is redundant); piece 8 is how one goes, with evidence.

## 5. What was measured, and what was not

Measured here (29 Nov 2026, 4 cores, 15 GB, runs through `tool/heavy.py` as the recipes do,
local server only, no GATE_* set):
- `just phone-frames --games 1`: 391 s wall with a fresh release web build, exit 0, peak 2.6 GB,
  holding all three heavy slots. It writes `pf.json` (26 kB), `pf.md` (3.4 kB) and
  `pf.raw.json` (204 kB): numbers only, no picture except `pf.lost.jpg` when a step is lost.
- The same game with every frame kept (a scratch wrapper around the tool, no repo edit): 5 min
  09 s with the build cached (map pass about 2 min, measured pass 166 s), 430 frames, 19 MB of
  JPEG (about 40 kB a frame at 411 CSS px, quality 60).
- Frame rates: screencast 2 to 5 a second at CPU 4x and 3 to 8 at 1x during moves; screenshots in a loop 22 (4x) and 36.5 (1x) a second at rest; virtual time unusable; the slowed clock gave about 12 frames for the deal's 500 ms slide (section 0).
- Faults (a) and (d) on the trees before their fixes: (d) shown, (a) not at 4 seats (section 0).
- GitHub's runners on main's run of 29 Nov: web build plus web smoke 90 s, harness 113 s; here the
  harness took 199 to 374 s (heavy history).

Not measured, said plainly:
- Whether the page can be made exactly 411.43 CSS px wide: Playwright takes whole numbers only; asking for 411 gives `innerWidth` 411 and a Flutter view 411 wide, and a screen-width override of 1080 px did not make it 411.43. 411 is 0.43 points narrower than his phone: a layout that breaks between 411 and 412 shows at 411 (it did for #217); one that breaks between 411.43 and 411 would be a false alarm, which the 411.43 size in the screen sweep (`frontend/test/helpers/screen_sweep.dart`) still covers exactly.
- The play-tester itself: no agent was written or run; its model choice rests on the quick test
  the lead reported plus the exam in section 4, which is the first thing to run.
- (b), (c), (e), (f), (g) were not re-played: (b) needs the held-`Date` injection (piece 5), (c)
  was not re-built before #215 (the cold-load strip of main shows the form in place from its
  first frame, which is what #215 fixed, but I did not film the before), (e) lives on branch
  `card-move` (not on main), (f) is what `just tap-hold` already plays (not re-run: its last run
  here took 9 min 16 s), (g) needs the phone to be the Seer (piece 2).
- A run on GitHub of the film; the token cost of an opus read of a whole strip (estimated: about
  1,600 tokens a page of 1568 px, 15 to 40 pages a game depending on how many moments changed).
- Flakiness over many runs: 10 games were played for this plan (one at 412, nine at 411; 4, 5 and
  6 seats; CPU 4x and 1x; one with the slowed clock). Two were lost, both by the scratch wrapper,
  not by the game: once by the tool's 412 written into `checks.shows` (piece 1 names it), once
  because a sixth seat joining changed too little of 02 for the "anything changed" marker (the
  wrapper then seated her untimed). No loss came from the app or the server. Ten is not a flake
  rate; the A/A runs of section 4 are where it gets measured.
