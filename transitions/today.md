# Phase changes today (main, 29 Nov 2026)

Films: exam-07 (host, table four, Drunk), exam-01 (guest, Seer, stops in the night), exam-03 (Minion, night ends on the clock). All at 411 wide on the slowed phone. The camera catches 2 to 5 frames a second, so no 260 ms crossfade or 500 ms scene was ever caught mid-way. Times are ms since the moment began. Frame paths are `play-exam/<exam>/change/frames/000NN.jpg`. Contact sheets I made are in `scratchpad/sheets/` (deal-a, deal-b, night-in, flight-full, swap, dawn, minion-dawn, vote-in, end-in, what-a, what-b, again, guest-deal, guest-night).

## The one mechanism

Every screen change goes through one widget. `TableShell` (`frontend/lib/features/game/presentation/shell/table_shell.dart:201-223`) keys the shown screen (`screen|game|player`, plus `|wait` or `|board`). The key goes to `CardFlight` (around) and `SceneSwitcher` (`design_system/primitives/scene_switcher.dart`). Three things happen:
- **A crossfade** for every change, `Motion.settle` 260 ms on easeOutCubic. The new screen fades in over the old one, which stays whole. This covers wait to content as well as phase to phase.
- **Two scenes**, `Motion.scene` 500 ms (`_sceneBetween`, table_shell.dart:318-328). **The dusk** is 02/03 to 04/06: a sheet drops from above on a paper lip, the table dims to 50% and the village layers travel. **The dawn** is 04/06 to 08: the night sheet sinks off the bottom. A change that comes while a scene runs is swapped in place, with no fade (scene_switcher.dart:215-219).
- **One shared element**: `CardFlight`, own card from 04 to "You" on 06, `Motion.carry` 450 ms (`design_system/feel/card_flight.dart`).

The end board's reveal (`EndRevealDriver`, `features/game/presentation/end/end_reveal.dart`) and What happened (`EndNight`, `end/end_night.dart`) each run on their own clock inside the end board. No screen has an entrance of its own: rows, boards and headers show up whole on the crossfade's first frame. A screen whose `/me/` is still loading shows its "wait" frame first (`shell/waits.dart`). That gives two changes in a row: scene or crossfade into the wait, then a crossfade into the content.

## Each change

| Change | Trigger, first visible change | What the player sees (frames) | Carries across | Pops / late | Documents say |
|---|---|---|---|---|---|
| 02 to deal to 04, host | Tap at about 1.3 s (pressed #45 1404; busy lantern #46 1776). 02 still at #48 3055 | #49 3451: CardWait, which is the full village with moon, a plain "Your card" title and an empty navy body. #50 4514: the real 04 (paper banner with clock 58 s, paper mat, card, "Look first"). #50 to #52 6525: card is a plain navy back. #53 6986: the game's back (house) appears | Nothing (scene) | The wait and 04 have different layouts: title becomes a banner, the village goes under the mat. Card back about 2.5 s late | feel.md:256, dusk 500 ms "While /me/ loads, the card's own frame is what is lowered" |
| Same, guest | Host's tap (socket). 02 at #24 1711 | #25 2100 CardWait; #26 2962 04 with plain back; #28 (still) back present | Nothing | Same two pops | same |
| 04 to 06 board, host | Others ready (0). Pips "2 of 4" #78 1989 | #79 2408: 04's paper mat is gone in one frame, the bare card sits over the village. #80 2953: board fully in, the card still big at its take-off spot. #81 3329: card has landed in "You" | Own card (flight). Banner stays in place, its words change | Mat vanishes in one frame. Card holds about 0.5 s, then flies (the same in guest #50 2607, #51 3183, #52 3574) | feel.md:271 still says "plain crossfade, no wipe". PR #231 flight |
| Night action done to waiting | Tap Swap (about 1.7 s) | #93 2165: button becomes "Chosen ✓", picks dim, board unchanged | Whole screen | Nothing | spec "Chosen on the tap" |
| Night to 08 (dawn), last action | Last choice, about 2 s | Night still at #94 3589. #95 3901: talk with My night UP. "You" face blank, seal a black dot, no wood frame, plain foot. #97 4479 Drunk portrait and seal emblem. #98 4796 wood frame. #100 5323 cobbled foot | Banner position (the night sheet sinks, the talk's banner sits in the same place) | Four layers late, 0.6 to 1.4 s | feel.md:320 dawn 500 ms; first-time-play:610 My night up on opening |
| Night to 08, on the clock (Minion, exam-03) | Window closes | #93 1406 night. #94 1641 talk, no frame, seal or foot. #96 2396 frame and seal. #97 2618 foot | same | same, 0.75 to 1 s | same |
| 08 to 09 | Others ready (0) | #123 528 talk. #124 1691: vote rows all there in one frame, sigils blank navy discs. #125 2159 sigils drawn | Wood frame and foot are the same (the crossfade hides that). Banner place | Rows land in one frame. Sigils about 0.5 s late | feel.md:326 "Day to day: a plain crossfade" |
| 09 to end board | Last lock (0) | #145 1858 vote, "2 of 4 locked". #146 2436 dawn sky, gallows, lantern, Bea lifted big mid-reveal. #147 2700 HANGED, banner. #149 3538 settling. #150 tags down | Wood frame and foot roughly | Every picture changes on a 260 ms crossfade, then the reveal (about 2 s). Guess: an `EndWaiting` with the night village header (waits.dart:135-150) can show between them while results load. Not caught | feel.md:341/353 crossfade, "the band's scene rises" (pass 5, not built); end-board.md section 8 |
| What happened, in | Tap | #151 18 to #153 504 tags and dealt thumbnail fade. #154 839: night sky, moon, lantern out, "The cards as dealt.", "The result" scrap, "Go on". #155 1144 Host's card turned to dealt (Drunk) | Whole board | Choreographed: veil `scene`, turns | end-board.md:388 |
| What happened, out | Tap "The result" | #162 6699 last step. #163 8169: tags, ribbon, final faces, lit lantern all back. The sky is still dark and fades back to dusk by #165 8618 | Board | Board content cuts back at once (`EndNight.close()` sets the clock to 0, end_night.dart:139-144). Only the veil fades (AnimatedOpacity 500 ms) | end-board.md:390: "Dawn returns. The cards turn to their final faces..." `scene`, not built as written |
| Play again to 02, host | Tap at about 1.1 s (busy #174 1185) | #176 2232 end board, still in its What happened night. #177 2983: 02 | Nothing | Whole picture swaps on a 260 ms crossfade | feel.md:367 says "every phone then takes the same dusk". The dusk only comes at the next deal; end to 02 is a crossfade |
| Play again, guest; end to 04 directly | Not filmed | From code: crossfade (end to 02); a deal from 02 is a dusk | | | |
| Arriving late / waking | Not filmed | From code: a cold load shows `OpeningWait` (01's village and title), then crossfades to whatever phase, so the night or the vote fades in over 01's village. Waking from 04/06 into the talk plays a dawn, late. Waking into the vote crossfades. A phone that saw the game played (latch `inPlay`) and wakes at the results plays the whole reveal. A fresh load at results shows the settled board (end_screen.dart:21-32) | | | end-board.md:275 |

## The changes in prose

**The deal.** The tap waits about 2 s on the server, covered by the busy lantern. Then the dusk lowers *CardWait* (waits.dart:44-78). Its layout predates 04's banner: a plain title and the village backdrop, but no `ClockBanner` or mat (compare your_card_screen.dart:125-140). About a second later the real 04 crossfades in over it: the title jumps into a banner, the village goes under a paper mat and the clock appears. The card then shows a plain back for about 2.5 s before the game's back pops in (`_warmBack` precaches it, table_shell.dart:102-118, but too late on this phone). That is three visible changes in about 3.5 s, and only the first is choreographed. On a phone where `/me/` comes back during the dusk, 04 is swapped in place inside the moving sheet (a cut).

**04 to the board.** This is the most choreographed change. The weak points: `CardFlightFrom` hides all of 04's card section, mat included, in the take-off frame. The card then sat still on the board for about 0.5 s in both films before moving. Guess: the flight's clock starts post-frame after the board's first build (card_flight.dart:220-224), and on the slowed phone that frame is slow. Also unexplained: in both films the mat drifts a few px down in the 2 s before take-off (#75 to #78; guest #45 to #49).

**The dawn** works as a sheet, but the day it uncovers is unfinished for up to 1.4 s: `BoardFrame` wood, the seal's emblem, the cobbled foot and the role portrait all load after. Nothing warms the talk's pictures. The talk has no layered dawn header today, so feel.md:125's "the roofs, the sun, the birds" travel does not happen.

**08 to 09** is a 260 ms content fade inside the same frame. The three rows exist from the first frame, and their sigils fill in about 0.5 s later.

**09 to the end** swaps everything at once, banner and board for sky, gallows and lantern. The reveal starts on the board's first frame (beat 0 hold 400 ms). Nothing from the vote carries in (the hanged row does not become the lifted card).

**Play again** is a plain crossfade from the end board to the table, even from What happened's night.

## Ranked, most sudden first (as a player at the table would feel it)

1. 09 to end board: every picture replaced in 260 ms, possibly through a night-village wait (guess), with nothing carried across.
2. Play again to 02: the end board becomes the lobby in 260 ms.
3. Deal to 04: the dusk is good, but a second layout swap follows a second later, then the card back pops 2.5 s after that.
4. 08 to 09: rows appear in one frame, sigils pop half a second later.
5. Dawn into 08: the scene is fine; the frame, foot, seal and portrait pop in over 1.4 s.
6. "The result" out of What happened: the board cuts back, only the sky fades.
7. Late arrival / reload: 01's village fades into the phase (expected, rare).
8. 04 to board: the mat vanishes in one frame and the card hangs, then the flight is smooth.
9. What happened in: staged fade, sky and turns.
10. Action done to waiting: in place.

## Building blocks that exist

- `SceneSwitcher` with `SceneKind.dusk`/`dawn`: paper sheet, lip and shadow (`_Edge`), dim, `SceneArrival` and `ArrivalShift` for headers that travel further, `LayeredArt` layer spans (moon, clouds).
- `CardFlight` (From/To/Above/Picture): a generic tagged shared element across one change. Only `CardFlightTag.own` exists.
- `EndRevealDriver` and `RevealPaint`: paint-only timeline beats (lift, turn, stamp, banner, drop, stagger rows).
- `EndNight`: veil fade `scene` and `PaperFlip` turns.
- `Motion` tokens: settle 260, carry 450, scene 500, stagger 150, land.
- `precacheHeader`, `EndBoardArt.warm` (called from 09, vote_screen.dart:165), `precacheCardBack`/`precacheWerewolf`: the warming pattern. Nothing warms 08/09's frame, foot, seal or sigils.

## Constraints against today

- **No added waits.** Met. Arriving screens take touches from frame one (scene_switcher.dart:41-46), a finger lands the flight, a tap skips the reveal. The waits players feel are the server: about 2 s from the deal tap to the dusk, about 1.9 s from Play again to 02, 1.7 to 2.4 s from the last ready or lock to the next screen. Every transition itself is 500 ms or less.
- **Performance.** No BackdropFilter or blur in any transition. Costs:
  - Every crossfade is a full-screen `FadeTransition` over a `RepaintBoundary` (an offscreen layer each frame on web).
  - The dusk moves the layered village, whose shadowed layers use `saveLayer` each (layered_art.dart:331-336; mood_paint.dart:66-69).
  - Paper pictures use a `ShaderMask` (screen_frame_layout.dart:375, in its own boundary).
  - The end reveal is paint-only.
  - The flight's first frame is the board's full build, the likely cause of the hold.
- **Phones arrive at different times.** Each phone changes when its own `/me/table/` (then `/me/`) answers. There is no shared start, and the wait-then-content double change happens per phone. The host's and guest's dusk differ by whatever their fetches took.

## Docs out of date with the code

- feel.md:271 (04 to board, "plain crossfade") predates the flight.
- feel.md:367 (Play again "takes the same dusk"): end to 02 is a crossfade.
- feel.md:125 (dawn header travel): the talk has no layered header now.
- end-board.md:390 ("The result" as a `scene`): today it is a cut plus a veil.
- table_shell.dart:262 and 289 comments: CardWait no longer matches 04, and TalkWait has no "layered dawn".
