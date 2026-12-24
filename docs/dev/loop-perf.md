# The performance loop

One improvement a round to how the app runs in Chrome on an Android phone, by a fresh agent, then
reviewed by one who is told only the purpose. How a round runs: `docs/dev/loop.md` (its five-round limit does
not apply: this loop runs until the owner stops it). The bench, the baseline and what the lab can say:
`docs/dev/chrome-performance.md`. Every round starts from the biggest measured cost left.

Limits: nothing a player sees gets plainer or different without pictures first; no added waits; the rules
of the game and every test about hidden information stay.

## Candidates, largest first

1. The deal: round 1 took more than half of its frame work. What is left: the Hold ring's breath lays out and repaints the whole
   card on each frame (round 2), then the first frames, where the table is built again and 04 is built.
2. Opening: about 2 s of the app's own work at 4x after the download, in blocks of up to 475 ms; a repeat visit is
   that work alone, and is not measured yet. What is downloaded belongs to the service-worker work (#471).
   The bench's download (about 8 s) is longer than a player's (about 4 to 5 s, by arithmetic): its server sends files
   uncompressed and its build lacks the app's own service worker. This round starts by giving the bench both
   (`tool/phone_frames/app_server.py`, and `node web_worker/fill.cjs` in `tool/phone_frames/run.sh`), then measures first and repeat visits again.
3. Set-up builds and draws the whole screen for one role added (0.7 to 0.9 s a tap).
4. Screen changes: 1.0 to 1.7 s each; the parts not built, laid out or painted are not named yet.
5. Text measured again on each rebuild (75 to 200 ms of most steps).
6. A tap's first visible change is 0.3 to 0.75 s at 4x, and longer for a card chosen at night (0.6 to 0.9 s) and a
   name chosen on the vote (0.6 and 1.3 s in two runs); how much is the lab's drawing is not known. A second tap undoes a choice,
   so a slow answer can cost the choice.
7. Pictures drawn late, seen in two films of the JavaScript build at 4x: blank portraits in the talk's deck, its wooden frame and cobbles,
   the card back on 04 plain before its stars, the player's own seal missing after Ready (perhaps state, not speed).
   Not checked on the WebAssembly build.
8. Not measured: scrolling, a repeat visit of the WebAssembly build, skwasm's memory over several games.

## Log

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 0 | Measured main at `2e4b4b7` with the build players get | The page of 3 Dec measured the JavaScript build | The new baseline, in `docs/dev/chrome-performance.md` | Screens now rest and the main thread no longer waits on graphics: the cost has moved from drawing at rest to opening, the deal and rebuilding whole screens. |
| Bench | It waits for the drawing thread's last picture, measures the build players get and stops when another one ran, and gives each moment's time by phase | A whole game lost "night pick Left" in 2 of 3 runs; the build measured by default was the JavaScript one | No step lost in three whole games and three runs to that step | A picture arrives after the page's frame has ended. The hold on My night that would not open in films was the lab's: the JavaScript build draws in the page, about 0.4 s a frame without a graphics chip, and the hold waits four frames on a busy page. In the build Chrome gets it opened every time (3 at 4x, 1 unslowed). |
| 1 | Torn paper that holds still is kept as one drawing and sent again whole | The app's frame work on the main thread, 4x, 3 runs a side: the deal 2419 ms (2184 to 2565); one role added 701 (582 to 831) | The deal 1052 ms (976 to 1185), every run below every run before; one role added 505 (427 to 645), the ranges overlap, so not proved | Less work, not a quicker answer: the time from a tap to its first change was level in all 24 moments of a game (4 runs a side). The drawing thread's work did not move (5556 to 5725 ms, inside the spread). `just speed-verdict` does not judge processor time, so that measure and its rule were written down before the runs that count. 284 of 300 screen states are the same to the pixel; 16 night-board states differ by one step of 255 in at most 53 pixels. |
