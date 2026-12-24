# The performance loop

One improvement a round to how the app runs in Chrome on an Android phone, by a fresh agent, then
reviewed by one who is told only the purpose. How a round runs: `docs/dev/loop.md` (its five-round limit does
not apply: this loop runs until the owner stops it). The bench, the baseline and what the lab can say:
`docs/dev/chrome-performance.md`. Every round starts from the biggest measured cost left.

Limits: nothing a player sees gets plainer or different without pictures first; no added waits; the rules
of the game and every test about hidden information stay.

## Candidates, largest first

1. The deal: round 1 took more than half of its frame work, and round 2 found the rest of its paint too small to prove. What is left is
   its first half second, where the table is built again and 04 is built: 3 to 5 frames over 50 ms, the worst about 100 ms.
2. Opening (`just phone-frames --openings`): 2.3 s of the main thread's work at 4x on a first visit, 1.6 to 2.1 on a repeat one.
   About 0.5 s of it readies the secrets' pictures beside 01's first picture, and every picture is decoded twice.
   What is downloaded belongs to the service-worker work (#471).
3. Set-up builds and draws the whole screen for one role added (0.7 to 0.9 s a tap).
4. Screen changes: 1.0 to 1.7 s each; the parts not built, laid out or painted are not named yet.
5. Text measured again on each rebuild (75 to 200 ms of most steps).
6. A tap's first visible change is 0.3 to 0.75 s at 4x, and longer for a card chosen at night (0.6 to 0.9 s) and a
   name chosen on the vote (0.6 and 1.3 s in two runs); how much is the lab's drawing is not known. A second tap undoes a choice,
   so a slow answer can cost the choice.
7. Pictures drawn late, seen in two films of the JavaScript build at 4x: blank portraits in the talk's deck, its wooden frame and cobbles,
   the card back on 04 plain before its stars, the player's own seal missing after Ready (perhaps state, not speed).
   Not checked on the WebAssembly build.
8. Not measured: scrolling, skwasm's memory over several games.

## Log

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 0 | Measured main at `2e4b4b7` with the build players get | The page of 3 Dec measured the JavaScript build | The new baseline, in `docs/dev/chrome-performance.md` | Screens now rest and the main thread no longer waits on graphics: the cost has moved from drawing at rest to opening, the deal and rebuilding whole screens. |
| Bench | It waits for the drawing thread's last picture, measures the build players get, and gives each moment's time by phase | A whole game lost a step in 2 of 3 runs, on the JavaScript build | No step lost in three whole games | A picture arrives after the page's frame has ended. "My night" not opening in films was the lab's: the JavaScript build draws in the page, about 0.4 s a frame there. |
| 1 | Torn paper that holds still is kept as one drawing and sent again whole (#487) | The deal's frame work on the main thread, 4x, 3 runs a side: 2419 ms (2184 to 2565) | 1052 ms (976 to 1185), every run below every run before; one role added: the ranges overlap, not proved | Less work, not a quicker answer: a tap's first change was level in all 24 moments, and the drawing thread's work did not move. `just speed-verdict` does not judge processor time: write that measure and its rule down before the runs. |
| 2 | Not shipped (branch `perf-r2-deal`): the Hold ring's breath and the teaching wave move by paint alone | The same measure on top of round 1, 4 runs a side: 1014 ms (953 to 1298) | 919 ms (856 to 963): the ranges overlap, so no gain by the rule written first | Its cause was found before round 1 landed, which had already made most of that paint cheap. Trace again on top of the last change before building the next. |
| 3 | The bench measures opening the app, first and repeat visits, with the live host's compression and the app's own worker | First visits only, uncompressed: 10.3 to 12.5 s to 01 | 6.1, 3.0 and 2.3 s (first, second, later visits) | Flutter's "first frame" is an empty screen here: the first picture comes about 1 s later, in the lab's software drawing. |
