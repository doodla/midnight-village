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
2. Opening (`just phone-frames --openings`): 1.6 to 2.2 s of the main thread's work at 4x on a first visit, 1.1 to 2.0 on a repeat one.
   Left: keep the launch mark until 01 is drawn (`flutter_bootstrap.js` takes it away at an empty first frame). What is downloaded is
   the app loop's.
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
| 0 | The baseline, with the build players get | | | The cost moved from drawing at rest to opening, the deal and rebuilding whole screens. |
| Bench | It waits for the drawing thread's last picture (#483) | A step lost in 2 of 3 games | None in 3 | "My night" not opening in films is the lab's JavaScript build. |
| 1 | Torn paper at rest is kept as one drawing (#487) | The deal's frame work 2419 ms | 1052 ms | Less work, no quicker answer to a tap. `just speed-verdict` does not judge processor time. |
| 2 | Not shipped (`perf-r2-deal`): the Hold ring and the wave move by paint alone | 1014 ms | 919 ms, the ranges overlap | Trace again on top of the last change before building the next. |
| 3 | The bench measures opening: first and repeat visits, compressed, with the app's worker | | 01 after 6.1, 3.0 and 2.3 s | Flutter's "first frame" is empty here; 01 comes 1.2 to 2.1 s later at 4x, about 1 s of it one picture on the drawing thread (a wait for the lab's drawing, and 0.2 s of work `--cpu` does not slow). Compare only runs taken in turns. |
| 4 | The secrets' pictures are readied behind 01, not beside it; one drawn at its full size is decoded once | Processor to 01, medians: 2.32, 2.40, 1.79 s (first, second, later visit) | 1.95, 2.00, 1.20 s; the first visit not proved (one run in four overlaps) | 56 decodes became 41, 2 of them before 01. 01 itself comes no sooner; the last picture is ready 1.3 to 1.7 s later (medians). Measured before f3536049 (02's strip first, hurried on Start or Join). |
