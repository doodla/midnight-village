# Look back: why our checks missed what the owner found

Read-only study at origin/main (5620741, 29 Nov 2026). Sources: `docs/dev/owner-feedback.md`,
`docs/dev/status.md`, `git log`, the fix commits' messages and stats, the reviews in the scratchpad
(`clock-jumps-REVIEW.md`, `card-move-REVIEW.md`, `clock-banner-REVIEW.md`, `press-2-REVIEW.md`).
"Why missed" is my reading of those texts; where a commit says it outright I say "(commit says)".
Where I inferred it, I say "(inferred)". Nothing was run.

## Reason codes

- W wrong width (tests at 360/390/412; he has 411.43)
- R test build was not the release build
- S a still picture where the fault is in motion or timing
- B a widget test where the fault needs a real browser
- L only the live host causes it
- X a state the tests never reach (named in the row)
- N nobody looked at the picture that showed it
- C a check existed but could not fail (named in the row)
- T a taste call, not a fault
- U never specified
- P a check or the spec pinned the wrong behaviour (new)
- H only a real phone shows it: its gesture or its graphics chip (new)
- M never measured (new)

Play-through column ("PT"): could a bot game in a real browser at 411 wide on the release build, with
frames kept through the movements, have shown it?
- yes
- inj = yes, but only with a fault put in on purpose (slow network, a held Date header, a stepped
  phone clock, a dropped socket, a second build served)
- live = only on the live host
- no

The first column is a row number. "Words" are the owner's, verbatim where short. Rows 1 to 12 are the
ones you named; rows 13 to 31 go back to 21 Nov.

## The rows

| # | Date | His words | The fault | Fix | Why missed | PT | Check added, and is it still needed with a play-through |
|---|---|---|---|---|---|---|---|
| 1 | 29 Nov (review of branch `card-move`; not on main, no PR yet) | none; the reviewer's probe | Let go of a held face while the card flies to the night board: 04 draws the face again over the flying back, 1 to 4 frames (two own cards) | not yet fixed; review says latch `whole` at take-off | **S** (motion; every still state is clean). Second: X (letting go 30 ms into the flight) | inj: yes only if the bot lets go at chosen offsets into the flight; frames kept | Review proposes `card_flight_shell_test.dart` widened to every frame after the release, plus break `card_flight_face_back_on_release` (proposed, not verified as added). Still needed: yes, it steps 5 ms at a time; a play-through hits a 30 ms window only by scripting it |
| 2 | 28 Nov | "The timers up top are all different styles and widths." | Five screens (04, 05, 06, 08, 09) each had their own clock look | #229 one `ClockBanner` | **U** (no rule that the clocks match across screens). Second: N (contact sheets compare each state with main, never one screen with another) | yes: frames of 04, 05, 06, 08, 09 in one game show five clocks. Needs something to compare their boxes | `clock_banner_test.dart` + break `the_clock_slot_sized_to_its_number`. Still needed: yes (it also tries "60:00" and text 1.6, which one game never reaches). Its cross-screen half a play-through could hold |
| 3 | 28 Nov | "The timer is fucked. Keeps jumping around." | The talk clock jumped 15 s and counted back up | #214 one server clock, moved only forward | **L** (commit says: the live host holds the `Date` header 10 to 15 s; local server's `Date` is always fresh). Second: X (stale `Date` carried through a whole stage; #208 cut reads from 22-26 to 4 so one stale `Date` lasted a stage) | inj: the builder reproduced it in a 7-seat release game at 412 with `Date` held 15 s by a proxy. A play-through without the held `Date` shows nothing | `stage_clock_steady_test.dart` (12 seeds, every frame type, `Date` held to 20 s), `server_clock_test.dart`, break `clock_takes_each_answer_as_now`. Still needed: yes, seconds, seeded, and the play-through could only run one seed |
| 4 | 28 Nov (found in review of #214, not by the owner) | none | A step of the phone's own clock mid-game left the countdown 20 s short to the end | #216 | **X** (the phone's clock stepping; the test's skew was a constant, commit and review say) | inj: needs the clock stepped in the page (Playwright/CDP) | steps in `stage_clock_steady_test.dart`, `server_clock_test.dart`, break `clock_ignores_phone_clock_steps`. Still needed: yes |
| 5 | 28 Nov | "On the home page, when I tap, the name field also drops." | The field's paper lifted 4 px while focused; Android Chrome drops focus on touch-down outside the field, so it fell on the tap | #215 | **B** (commit says: measured in the release web build with touch; widget tests never lose focus that way). Second: U (no "a touch moves nothing else" rule) | yes: a touch on the home page in the release build, frames kept | `settled_parts.dart` run by `settled_test.dart` over all catalogue states, break `a_field_lifts_with_its_focus`. Still needed: yes for the other screens the bot does not touch. The browser-only focus part is only a play-through's |
| 6 | 28 Nov | "things jump when the page loads and settles. Looks noob" | Whole form moved up 20 px (56 px on a slow server) when "{n} at tables" arrived; field rose 4 px when autofocus landed | #215 | **X** (the late arrival of the tables line; fixtures had it on the first frame). Second: S (every picture is the settled one) | yes: frames from first paint. 20 px shows on a local server; more with a slow one | `settled_parts.dart` (first frame to first touch nothing moves), break `the_home_foot_waits_for_its_numbers`. Still needed: yes for fixtures; for screens a bot visits, only a play-through sees data arriving late. Known open: top art arrives about a second in |
| 7 | 28 Nov | "The images are all gone dude" / "All our checks. How is shit breaking" | Talk screen drew the deck as name-only chips at his width | #217 plan tries fewer piles per row | **W** (commit says: 411.43; at 411 names only, at 412 tiny 48 pt pictures; 412 was every test's width). Second: X (6 seats, 8 roles with long names: "Troublemaker", "2 Werewolves", "Insomniac", "Villager"; `phone-frames` deck has 6 roles, below the 7-role trigger) | yes: at 411 and with a deck of more than 6 roles | `talk_deck_portraits_test.dart` (every recorded talk `/me/` x every sweep phone, 411.43x784 added), catalogue states `08-talk-6-roles`/`8-roles`, break `talk_deck_four_to_a_row_or_words_alone`. Still needed: yes, it covers every recorded deck at every phone |
| 8 | 28 Nov | same picture: button "left of centre" | "Ready to vote" about 24 pt off centre on every phone since #106 (24 Nov) | #217 | **N** (visible on every sheet for four days, nobody saw it). Second: U (no centred rule) | yes, if a rule or a person looks | sweep rule "button on the cobbles is centred" + break `cobbles_plaque_at_the_start_of_its_row`. Still needed: yes (cheap, every state) |
| 9 | 28 Nov (22 Nov entry is the same family; link is my reading) | 22 Nov: "Can't see another cards details till I remove/add a card" | A quick touch on a part with a hold counted as a hold when the page was busy (Chrome hands the lift over 2 to 3 frame starts late) | #220 (after #213, which made it rarer) | **B** (commit says: only a real browser; #213's fix still failed a reviewer's measurement). Second: X (a busy page while the finger is down) | yes: quick touches (80 and 150 ms) on every hold part with the CPU slowed 4x. That is what `tool/tap_hold` already does | `tool/tap_hold` (`just tap-hold`), `TAP_HOLD_BREAK=1`; no `prove-guards` entry yet (status.md). Still needed: it IS the play-through for this; fold it in rather than keep both |
| 10 | 28 Nov | "I remember saying the own role card should be hidden as well." | Night board drew the player's own card face up with its role | #222 | **P** (#73, 23 Nov, built "your own card face up at night"; `first-time-play.md` said "that card is face up"; `paper_consistency_test.dart` tested the face-up tag, removed in #222). Second: U (his earlier word was not recorded) | no on its own: a play-through would show what the spec of the day said. With the rule, yes | `own_card_hidden_test.dart` (24 night states: no portrait or role name at rest), break `own_night_card_face_up_at_rest`. Still needed: yes, a rule, not a picture |
| 11 | 29 Nov (found by a builder in #230, not quoted by the owner) | none; breaks "a player's name is never truncated" | With 4 players the Seer's "or" tag covered the foot of a name | #230 | **C** (the sweep's "nothing lies on a name" did not count the label's paper; inferred from the new rule saying "paper included"). 12 swept states failed once the rule existed, so the states were reached | yes: 4 players, the Seer's turn (phone-frames never plays the Seer; its three games are Drunk, Troublemaker, Villager) | `night_board_rules.dart`, break `the_seers_or_on_a_name`. Still needed: yes, it holds 12 states |
| 12 | 29 Nov (from #229, found in its review/own check) | none | End board opened with an empty sky about 600 ms, then banner, roof, lantern, birds, gallows arrived one by one | #230 vote warms the end board's art | **S** (settled picture is complete). Second: B (art is fetched; widget tests have it bundled at no cost) | yes: first second of the end board in the release build, frames kept (the builder saw it at 411x784) | `end_board_art_test.dart`, skin_contract held-folder check, break `the_end_board_opens_without_its_art`. Still needed: the list-equals-what-is-drawn test is a mechanism; a play-through would also catch a slow warm-up. Medium |
| 13 | 24 Nov | "Every tap was delayed and took a second to respond." | Request left the phone 0.9 to 3.4 s after the finger (secure storage, interceptor hops); parts pressed late | #200, #207, #213, #192, #208 | **M** (nothing timed a tap; the lab test engine has instant frames). Second: H (his Pixel; the lab Chrome has no graphics chip) | inj: with the CPU slowed and 150 ms latency, yes for tap to first frame (this is `phone-frames`, built after the report). No for real graphics | `tap_leaves_now_test.dart`, `tap_budget.json`, `just phone-frames`, `speed-verdict`. Still needed: the unit test yes (cheap); budgets would be a play-through's |
| 14 | 24 Nov | "The game was very choppy" / "like a ppt" / "a lot of lag" | Screens at rest kept asking for frames; every frame redrew the whole screen on web | #204, #202 | **M** and **H** (primary M). Second: S (a still shows nothing) | no: needs the phone's graphics; frame counts and redraws at rest can be counted in a browser, so partly | `still_screen.dart` ("at rest draws nothing"), `clock_room_layout_test.dart`. Still needed: yes |
| 15 | 24 Nov | "updates are really slow ... 5-7 seconds ish" | A guest missed the start event and healed only on the 15 s poll | #191, #187, #179, #172 | **L**. Second: X (a missed or late socket event; stand-in servers never miss) | inj: drop the socket just before the deal | seat model `docs/dev/models/phone/seat/`, order tests, `just phone-timing` budgets. Still needed: yes (models and orders are exhaustive) |
| 16 | 24 Nov | "Reload only when nobody waits" | #83's reload at 02 stalled "play again" on a full reload | #190 `mayReloadNow` | **X** (a new build known at the moment of play again). Second: U | inj: serve a second build while the table plays again | `new_build_test.dart` rule table. Still needed: yes |
| 17 | 24 Nov | "there's no timer in some stages, even though there's one under the hood" | 04 had a server deadline and no clock | #186 | **U** (no rule that a timed screen shows a clock) | yes: frames of 04 | `stage_clock.dart` in the sweep. Still needed: yes (it reads the server's deadline in every state) |
| 18a | 24 Nov | "scale the image so the whole thing sits and showed in the frame?" | Role art cropped on 04 | #133 `HeldFace` 3:4 | **U** (no "art never cropped" rule). Second: N | yes | 04 sweep. Still needed: yes |
| 18b | 24 Nov | "There's a double label as well." | Team tag repeated the role name | #133 | **U** | yes | `RoleText.teamLabel`; copy tests. Still needed: yes |
| 18c | 24 Nov | "copy updated with different formatting so it's easier to parse" | Role text hard to read | #133 `RoleRules` | **T** | no | copy budget tests. Needed: yes |
| 19 | 24 Nov | "The links are not at all polished there are breaks." | Threads in "What happened" started and ended in mid-air | #139 `CardLink` | **U** (no geometry rule for thread ends). Second: W (end board sizes lacked his 412x915; commit says added) | yes if the bot opens What happened and steps through | `end_links.dart`, `end_night_sweep_test.dart` over every recorded night at 3 sizes and 3 text sizes. Still needed: yes (every recorded night) |
| 20 | 23 Nov | "it allows you to leave the page. Now you're sitting on the main page with a disabled button that says 'Deal to 5'" | 03 could be left with a wrong count, then a silent disabled button | #71 | **X** (leaving 03 with a wrong count). Second: U | yes, if the bot plays a clumsy host (12 cards for 8 players, taps Done) | scan test "no bare disabled main button", break `deal_button_silently_disabled`. Still needed: yes (global scan) |
| 21 | 23 Nov | "a tab left open showed a blank red box where the Werewolf should be" | A deploy removed a file an open old app still asked for | #82, #83 | **L** (a deploy under an open tab). Second: X (old code, new bundle) | inj: two builds, swap while the app is open | `asset_release_test.dart`, `skin_contract_test.dart`, post-merge deployed check. Still needed: yes |
| 22 | 23 Nov | "'My Night' ... floats: depending on where I tap it, it shows up in a different spot." | Asked-for info appeared at the touch | #64 a sheet; later hold on the note | **U** (no rule where asked-for information appears; now prose in the design-system README) | yes: tap in different places, compare | mostly prose rule. Mark: I did not find a mechanical check |
| 23 | 23 Nov | "The vibration on the card ... I don't like it" | Vibration on the card | #64 | **T** | no | `feel.md` rule. - |
| 24 | 23 Nov | "The card, 'What happened?' is kind of dumb. It should be like a pop-up" | Story as a card on results | not done (status.md: decided, not built) | **T** | no | none |
| 25 | 23 Nov | "images for the roles ... the name shouldn't be on the right ... merge those two" | Text-heavy results, two screens | end board #112, #148 | **T** | no | `end-board.md` spec; sweeps |
| 26 | 23 Nov | "The timers aren't really explained" | No caption | #71 | **T** | no | none |
| 27 | 23 and 24 Nov | "the text sizes are so huge ... especially around the names" | Mock sizes copied | #70 type scale | **T** (second: U, no scale rule) | no | `type_guard_test.dart`. Needed: yes |
| 28 | 22 Nov | recording: one back swipe closed the sheet and left 03 | Sheet dragged shut before Android claimed the swipe, so the Back also left the page | `a71affc`, `b28fe3d` | **H** (Android gesture navigation) | no: a browser cannot make Android's system back gesture | `back_test.dart` replays time-stamped touches. Still needed: yes |
| 29 | 22 Nov | "Wrong. I held it a long time." (card hold opened nothing) | Hold read at 0.5 s; holds of 0.40 and 0.43 s opened nothing; his long hold NOT reproduced | hold 0.3 s; later #200, #213, #220 | **U** (hold length). Second: B | inj: real touches of 0.3 to 0.8 s on 03 cards, busy page. Whether this was ever the cause: I could not verify | `back_test.dart`, `hold_frame_test.dart`, `finger_hold_test.dart`, tap_hold. Open |
| 30a | 21 Nov | "I need the number of players to be configurable" | host had no say on count | `98af392` | **U** | no | spec |
| 30b | 21 Nov | "It makes no sense to see the deck face down in the setup" | | `9291f1e`, `4425808` | **U** | no | spec |
| 30c | 21 Nov | "I can't edit any of the timers" | | `9291f1e` | **U** | no | spec |
| 30d | 21 Nov | "I don't see the doppelganger timer configuration" | | `9291f1e` | **U** | no | spec |
| 30e | 21 Nov | "The page says 'Scan to join' but it's a code" | App build with no `PUBLIC_ORIGIN` knows no link, showed code under "Scan to join" | `ae8863a` | **R** (the Android app, not the web build tests use) | no on web | `qr_picture_test.dart`, `table_screens_test.dart` |
| 30f | 21 Nov | "If I leave the game it says 'Not sent, try again.'" | Leave gave up after 10 s on a waking server; "try again" got a 400/404 | `1fafcb2`, `dd7ff80`, #56 | **L**. Second: X (slow answer; disposed provider mid-fetch, "by timing") | inj: slow the leave | `table_leave_test.dart`, `whileHeld` scan. Needed: yes |
| 30g | 21 Nov | deck editor only feedback was a greyed button flipping "Add N cards" | | not fixed (#8 open) | **T** | no | none |
| 30h | 21 Nov | Back and loading states "not at all handled" | | `f5b411a`, `6da8274`, #56 | **U** | inj: browser Back is scriptable; loading needs throttle | `back_test.dart`, loading clips. Needed: yes |
| 30i | 21 Nov | "3 or 4 seconds to load" / "so long to open the app" | | #59, `66c8e7c`; #11 still open | **M** | yes: cold load frames in release build with throttle | `phone-frames`, web smoke. Needed: they are the play-through |
| 30j | 21 Nov | install looked like "a generic Flutter thing" | | `50d1ce9` | **U** | no | launcher resources test |
| 30k | 21 Nov | "One person alone cannot try the game" | | practice players `10ac521` | **U** | no | none |
| 31 | 22 Nov | (relayed; the app was down 30 min) | Vercel `/api/:path*` missed a slash path in the same-address trial | #68 revert | **L** | live | post-merge deployed check (#77, #83). Needed: yes, it is the live host |

Not rowed: asks for features and mood (24 Nov: sound, atmosphere, "micro joy", "explore all directions";
22 Nov relays: practice players, looks, polish passes, "See 1 or 2 cards is ambiguous"); nothing in them
is a fault. Two known faults in status.md (04 and 06 react late to a press; 12 End jumps to its top on
its second frame) are not owner-reported; a play-through with frames would show both.

## 1. Counts per reason (primary reason, 43 rows; 18a to c and 30a to k counted one by one)

| Reason | Rows | Which |
|---|---|---|
| U never specified | 14 | 2, 17, 18a, 18b, 19, 22, 29, 30a, 30b, 30c, 30d, 30h, 30j, 30k |
| T taste call | 7 | 18c, 23, 24, 25, 26, 27, 30g |
| L only the live host | 5 | 3, 15, 21, 30f, 31 |
| X a state never reached | 4 | 4 (phone clock stepped), 6 (data arriving late on 01), 16 (new build known at play again), 20 (03 left with a wrong count) |
| M never measured | 3 | 13, 14, 30i |
| B widget test where the fault needs a real browser | 2 | 5, 9 |
| S still picture, fault in motion or timing | 2 | 1, 12 |
| W wrong width | 1 | 7 |
| N nobody looked | 1 | 8 |
| P check or spec pinned the wrong thing | 1 | 10 |
| C a check existed but could not see it | 1 | 11 (the sweep's name rule did not count the label's paper; inferred) |
| H only a real phone | 1 | 28 |
| R test build was not the release build | 1 | 30e |

Counting every mention (second reasons too): X about 11, S 3, B 4, U 20 or so. "State never reached" is
the thing most often behind the faults he found on 28 Nov: stale `Date`, a stepped clock, late data,
more than 6 roles, 4 players as Seer. Only one fault in the whole list (row 7) is a plain "wrong width".
"Test build not the release build" appears once (row 30e, and the Android build, not the web one):
the web checks already use the release build.

Play-through verdicts (PT column, 43 rows): yes 15 (2, 5, 6, 7, 8, 9, 11, 12, 17, 18a, 18b, 19, 20, 22, 30i);
yes only with a fault put in 10 (1, 3, 4, 13, 15, 16, 21, 29, 30f, 30h); only the live host 1 (31);
no 17 (10, 14, 18c, 23 to 28, 30a to d, 30e, 30g, 30j, 30k). Of the 12 rows from 28 and 29 Nov: 8 show
at 411 with no injection (2, 5, 6, 7, 8, 9, 11, 12), 3 only with a fault put in (1, 3, 4), and row 10 not
by itself (it matched the spec). Of the 43, most "no" rows are taste or feature asks, not missed faults.

## 2. Moments a play-through must include (for the yes and inj rows)

The game: a real backend, the release web build, one phone at 411 wide (viewport 411 reproduced row 7;
whether 411.43 itself can be set is not verified), touch events, CPU 1x and 4x, frames kept at every
step. This extends `tool/phone_frames` (already: release build, 412x915, touch, screencast, a host and
guest leg, three games). Moments:

1. Cold load of 01: frames from first paint until 3 s, with the "{n} at tables" line arriving late (rows 6, 30i).
2. Tap blank ground, the name field, Join, Start on 01: frames of the touch-down (row 5).
3. 02 with a 6-seat table; host sets a deck of 8 roles (2 Werewolves, Troublemaker, Insomniac, Villager, Seer, Drunk, Minion or the owner's) for 6 seats (rows 7, 8).
4. 03: set 12 cards for 8 players and tap Done (row 20); quick touch (80 and 150 ms) on role cards and steppers with the page busy (row 9).
5. Deal; 04 with the card face down; hold the card; let go while the night opens (rows 1, 2, 17, 18a, 18b).
6. Night opens while the player holds their card face up, and let go at 0, 30, 100 ms after (row 1).
7. 06 night board for each role including the Seer with 4 players (row 11), and 06 with the player's own card at rest (row 10).
8. Watch the clock on 04, 05, 06, 08 and 09 at the same frame points; sample every second and compare the banner's box across screens (rows 2, 3, 4).
9. During 08 talk: hold My night; tap it in three places (row 22); the deck as pictures at 411 (row 7); "Ready to vote" centred (row 8).
10. Fault injection during 08: hold the `Date` header 15 s; step the phone clock +20 s and then -20 s (rows 3, 4).
11. Drop the guest's socket just before the deal; the host's start to the guest's screen (row 15).
12. Serve a second build while the table is at the end board and the host taps Play again (rows 16, 21).
13. 09 vote: pick, Lock in; the vote ends and the end board appears, every frame of the first second (row 12).
14. End board: open What happened and step through every move of a recorded-shape night (row 19).
15. Leave the table with a slow answer (row 30f); browser Back on 02, 03, a game screen (row 30h).
16. Frames kept through each movement: the card flight (04 to 06), the dawn, the reveal.

## 3. Checks that would become redundant (by file, my confidence)

Very little. The play-through reaches one game; the checks reach every recorded sample, every phone and
every text size in seconds. What a play-through could absorb:

- `tool/tap_hold/check.py` and `parts.py` (and `just tap-hold`): high (80%). It is already a browser play
  of the quick touch on every hold part; fold it into the play-through. No recorded break depends on it
  (status.md: "add a 'browser' runner kind, then the tap-hold break").
- `frontend/tool/web_smoke/smoke.cjs`: medium (60%), if the play-through opens a join link and reads
  `/commit.txt` the way it does. Not verified what else it checks (17 checks per #59).
- `tool/phone_frames` itself: not redundant, it becomes the play-through.
- `frontend/test/screen_cases/end_board_art_test.dart` (#230): low to medium (35%). A play-through catches a
  regression to an empty sky; but the test checks the warm list equals what is drawn without a network.
  Break `the_end_board_opens_without_its_art` depends on it: keep.
- `frontend/test/helpers/settled_parts.dart` / `settled_test.dart`: low (20%), only for 01 and the screens the
  bot visits. It covers the whole catalogue; breaks `a_field_lifts_with_its_focus`,
  `the_home_foot_waits_for_its_numbers` depend on it: keep.
- `frontend/test/screen_cases/own_card_hidden_test.dart`: low (15%); break `own_night_card_face_up_at_rest`
  depends on it; the play-through can only repeat the rule.
- `stage_clock_steady_test.dart`, `server_clock_test.dart`: not redundant. Breaks
  `clock_takes_each_answer_as_now`, `clock_ignores_phone_clock_steps` depend on them.
- `talk_deck_portraits_test.dart`, the 411.43 sweep size, `night_board_rules.dart`, `end_links.dart`,
  `clock_banner_test.dart`: not redundant (every deck, every phone, every text size).

New work for any of the above in the play-through: each recorded break would need a run through the
play-through to show the play-through kills it, as `prove-guards` requires; the browser runner kind is
not yet there (status.md).

## 4. Faults a play-through would NOT have caught, and what would

- Row 10 (own card face up): it matched the spec of that day. A rule: `own_card_hidden_test.dart`; and the
  owner's earlier word recorded in `owner-feedback.md`/the spec when he says it.
- Rows 23 to 27, 18c, 30g (taste): the owner's eyes, on pictures; the contact sheets already do this.
- Rows 30a to d, 30j, 30k (feature asks): a spec the owner has read; a cold-read playtest (#12).
- Row 14 and part of 13 (choppy, lag): a real phone or its graphics chip; the field speed summary (`just field-report`)
  once the owner plays a whole game in Chrome.
- Row 28 (Android back swipe): a real Android phone; `back_test.dart` replays the touches.
- Row 30e (Android build without `PUBLIC_ORIGIN`): a check on the Android build.
- Row 31 and row 3 on the live host itself: the post-merge deployed check against the live host; a proxy that
  holds `Date` imitates row 3 but not the live host.
- Row 29's "I held it a long time": never reproduced; needs his device or a new recording.
- Rows 1 and 4 are found only if the play-through aims at them (a release at 30 ms; a stepped clock).

## Could not verify

- That Playwright can make the page exactly 411.43 wide (viewport 411 reproduced row 7).
- Whether review fixes for row 1 (`card_flight_face_back_on_release`) were added; branch `card-move` is not on main.
- That the 22 Nov hold reports and #220 are the same fault (the commit does not name the owner).
- Rows 11, 12: the finder was a builder or reviewer, not an owner quote.
- Row 22: no mechanical check found.
- What `web_smoke` checks beyond #59's description.
