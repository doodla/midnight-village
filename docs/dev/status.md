# Status: what is open

The one list of what is open; nothing open lives only in a hand-over file or chat. One line each.
When an item is done, delete the line (history is `git log`). Issues are on GitHub; the owner's
board is `docs/dev/owner-board.md`. "(unchecked)": not confirmed still true on 28 November 2026.

- The server is LIVE: a merge that changes it deploys and migrates the shared database
  (`docs/dev/deploy-vercel.md`). A "main is red" issue: look now.
- Never roll back below the floor, `FLOOR` in `tool/promote_live.py` (the release job refuses it).

## Known faults (things a player can hit)

- Three screens are not yet "settled" (`frontend/test/screen_cases/settled_not_yet.dart`): 04 Your card and 06 Night board react late to a press; 12 End jumps to its top on its second frame.
- Nothing built on 28 November was tried on a real phone.
- Two phones can show the countdown about a second apart; the fix is the server's time in the `/me/` body (unchecked).
- Scanning and table links are not checked on a real phone; a native build needs `PUBLIC_ORIGIN`.
- The speed report is empty until a whole game is played in a browser (`just field-report`).
- #11 the app takes too long to open.
- #13 small phones: night board and Minion card text too small to read.
- #8 deck editor: not obvious what a change to the deck does.

## Decided, not built (the owner said yes; nobody has built it)

- Your card moves to the night board as one shared element (in progress: `card-move`).
- One clock banner style on every timed screen (in progress: `clock-banner`).
- Village title B on the first screen (#41; mocks on branch `mock-village-title`).
- Press-gaps: the card, the night board's papers and Ready press on the frame the finger lands.
- Remove the plain look (`Dress.plain`, `skin.dart`), after the design items above.
- #16 the phone sends `asked`, so a late request cannot overwrite a newer tap (server half is live).
- The night's story as a pop-up, not a card on the results screen (owner, 23 November; unchecked).
- #34 rename yourself while at a table.
- #28 polish passes, screen by screen.
- #12 rerun the cold-read playtest on the real screens.
- The atmosphere asked for on 24 November (eerie loopable theme, small joys): the sound layer is in, no sound is wired.

## Follow-ups (found by builders and reviewers)

- `tool/revert_release.py:49`: a commit hash made only of digits is read as a pull request number (flake).
- `.claude/hooks/post-edit-format.sh`: format-on-edit strips `# noqa` comments (unchecked).
- `tool/breaks_server.py` B4, B11b and `tool/breaks_app.py` F1: guards still beaten by their recorded break in `just prove-guards`.
- `tool/prove_guards.py`: add a "browser" runner kind, then the tap-hold break.
- `tool/breaks_kit.py`: add the frontend path so the own-night-card break re-runs.
- `tool/breaks_tools.py`: thirteen guards on `NOT_YET_PROVED` have no recorded break.
- `backend/apps/core/`: lobby settings accept unknown keys (unchecked).
- `backend/apps/onuw/`: no transition table for the phases (unchecked).
- `docs/dev/models/README.md`: the models are not run in CI.
- `tool/brief_areas.py`: the models brief prints the whole models README; `GAME` is unused.
- `tool/handover.py`: it does not refuse a wrong branch name (unchecked).
- Local tests are not shuffled (unchecked).
- `.claude/hooks/git/pre-commit`: the commit gate's timeout counts time waiting in the queue (unchecked).
- No check enforces ".claude/ change updates `docs/claude-architecture.md`".
- Something sets `core.hooksPath` to an absolute path in the shared clone; the guard then blocks commits (seen 28 November).
- The `/debug` toolbar (about 600 lines) stays: the check "Release has no debug toolbar" reads a marker from it.
- The instruction text is about 45k tokens over its limit (`tool/context_budget.py`): design-system README, first-time-play, `docs/design`, and 9.5k of future-scope docs (daybreak, series, solo).
- Unused code: `LobbyTaps.useCustomDeck` (`lobby_taps.dart`), `deckledRing` (`deckled_paper.dart`), `SliceArt.withSlice` (`end_art.dart`).
- A notice's and a text action's words must be a line of copy (buttons are done).
- About 80 local worktrees; squash merges hide whether their work is in main.

## Parked (stopped on purpose)

- Release-branch hardening: the owner said it "isn't super important rn".
- Guards part 3 (more recorded breaks): after the open guards above.
- `just speed-verdict` against the field numbers: needs an idle machine and real-phone numbers.
- #33 a few small sounds: on hold until the owner says why the four takes missed.
- Other looks than Shadow paper: until Shadow paper is good.
- Kept branches: `perf-server-2` (database pool) and `cheap-frames` (frame cost) wait for real-phone numbers.
- Kept branches: `atmosphere-proto` (believed replaced; the owner confirms), `atmo-art` (art, plan, music pick).
- Kept branches: `mock-village-title`, `mock-talk-top` (mocks for picks not built).
- Kept branch `sound-archive`: the ONLY copy of the 24 and 25 November tunes and sounds.

## Only the owner can do

- Play one whole game in Chrome (fills the speed report); set `FIELD_REPORT_KEY` so `just field-report` opens (unchecked).
- Click Enable for Web Analytics on Vercel (vitals' numbers, function latency and longer logs need Pro).
- Delete these 12 dead branches on GitHub:
- `001-backend-setup`, `ccr-2435dc07-33z3jn`, `ccr-3223d998-mc9fc0`, `discussion-square`, `end-board-3-reveal`, `end-board-5a-fit-wip`.
- `lobby-lane-gaps-2`, `press-1-pictures`, `press-2-pictures`, `screen-kit-guards`, sv/debug-harness (July), `talk-broken`.
- Import the live-branches ruleset (`docs/dev/rulesets/`).
- Detach the connectors unrelated to this repo.
- Try the 23 to 28 November changes on a real phone (My night hold, reveal, card press, clock); say why the four sound takes missed.
- Answer the questions at #24.
