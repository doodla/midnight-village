# The playtest loop

Whole games played on a local server, every player a real browser, looking for what goes wrong at a table. A round
is one kind of evening nobody has checked yet. The loop finds; the owner of each part fixes.

- `tool/playtest/serve.sh` keeps a server and both web builds up; `tool/playtest/run.sh <evening>` plays one
  (`tool/playtest/evenings.py` lists them). Each phone's screens and words go to `frontend/build/playtest_table/`.
- The end is checked against `tool/playtest/reckon.py`, the rules worked out apart from the server's engine.
- This bench reads the screen as a screen reader does, so a hold is a tap and the end board skips its reveal. Real
  holds are played in a second tab (`tool/playtest/holds.py`); motion is not judged here.
- The browser is Chromium only: the JavaScript build runs here (`--js`), Safari itself does not.

A fault is something seen, repeated (how many times of how many), and told apart from a fault of the bench.
A leak is never described here before it is fixed.

## Evenings, in order

| # | Evening | State |
|---|---|---|
| 1 | The movers on each other's cards: Robber, Troublemaker, Drunk, Insomniac | played |
| 2 | Odd endings: Minion with no Werewolf, Tanner hanged, the Hunter's pick, nobody hanged | played |
| 3 | The Doppelganger as each of the 11 roles | played |
| 4 | Reload in each stage, and a second tab | to finish |
| 5 | The network gone for 5 and for 40 seconds, in each stage | playing, the deal first |
| 6 | Someone leaves, joins late, never opens the game; the host leaves between games | |
| 7 | 3 and 10 players, long names, 360 x 640, large text | |
| 8 | Everyone taps in the same second; nobody taps; a tap as the clock runs out | |
| 9 | Five games in a row at one table, the deck and the talk's length changed between | |
| 10 | Evenings 1 to 3 again on a phone slowed 4 times, both builds | |

## Rounds

All at normal speed on the WebAssembly build, 411 x 915, unless a line says otherwise.

| Round | Played | Found |
|---|---|---|
| 1 | The movers, twice whole, two games each | Nothing: every card, death and winner right on every phone |
| 2 | Odd endings, twice whole, two games each | Nothing: Minion alone, Tanner hanged and the Hunter's pick all end right |
| 3 | The Doppelganger as all 11 roles, once each (Seer twice) | Every result right. A player who just swapped is also told "You slept." (5 of 5 looked at). My night draws the Werewolf or Mason she copied twice (2 of 2). Both with look and feel |
| 4 | A reload at 11 moments, a second tab at 7; both games stopped early by the bench | Every phone came back in about 3 s to its own place. A Troublemaker's first of two picks was gone after a reload (1 of 1), a tap to redo. To settle: a second tab showed the opening picture for 10 s and more here |
| 5a | A phone loses its line as the host deals, for 5, 20, 40 s or on and off, the browser told of it or not: 7 games on main at 37d13471, grace 25 s | She always got her card and her choice, but 48 to 68 s after the line went, however short the cut, and the table waited. The app's and the server's fixes are played next |
| 5b | The same on #480 (f3b9276d) with that day's app: 4 cuts, once each, and two who never open the game | The table goes on after 25 s without someone who shut the app before the deal, after 65 s if their phone died at the deal. One of the four who came back (5 s, told) was counted gone at 65 s, 2 s before her phone was back: no "Your card", but her choice was made. Her app's reads hung 10 s each on dead connections |
| 5c | #480 with #482 (d95e9503), told, old connections dead, over HTTP/2 as the live site: 8 games of 5, 20 and 40 s | Never counted gone; card 8 to 11 s after the line is back (one read hangs); card and choice in all 8. Over HTTP/1.1 (5 and 20 s, once each) three reads hang: 31 s, still in time. The page error in no_sleep.js on every guest's phone is gone with #475 |
| 5d | The same two, the phone on another network as the host deals, for 5, 20 and 40 s, HTTP/2, once each | Nothing: the card 0.5 to 1.4 s after the line is back, never counted gone |
| 6 | The Doppelganger's new card (#479) on main at dbc90793: 10 games, 7 roles copied; the server copying for her, a copy with 3 s and with 1 s left, a reload while the card is up | The card and My night right in all 10. A Robber copied with 3 s left has no time to rob. My night still draws the copied Mason twice (known) |
| 7 | On main at dbc90793: a reload at 12 moments, a second tab at the same 12, the Hunter, Tanner and Villager copied | Every reload back at its own place in 2 to 6 s, all ends right. A Troublemaker's first of two picks is gone after a reload (2 of 2 now), a tap to redo. The second tab's slow opening was this machine's load: alone, a second and a third tab draw the first screen in 2.5 s, as the first does |
| 8 | Main at 3e3b0e52 over HTTP/2: #480, #482 and #484 as they shipped; six more copies; two players with one name on her team; "Ready to vote" lost with the network | All ends right. Nobody told "You slept." after a turn, a copied player drawn once, both players of one name drawn. A phone cut for 5 s at the deal is back in 10 s, on another network in under 1 s; someone who never opens the game holds nobody up. A lost "Ready to vote" lands by itself on another network; with old connections dead the phone offers "Try again" while it also says "Ready" with its own seal lit, and the second tap took 11 s to land (2 of 2 timed; with the app loop) |
| 9 | On the same main, three games in a row: a fifth player tries a table that is playing, then joins it; a guest leaves the end board and comes back a game later; the host leaves the end board | Nothing: "That table is playing now." at the door, "Left the game" on every board, the next host named and dealing, all ends right. The host leaving from the table: asked Stay or Leave, the next one deals, told to remove a card first |
| 10 | On 3482d570 (with #488): the line lost for 5 s or 40 s the moment before each tap the table waits for, nobody tapping again (`lost_taps`), or tapping "Try again" | A lost tap is never sent again by itself. The swap (2 of 2), the Robber's, the Drunk's and the Doppelganger's choice (1 of 1 each) are lost though the phone is back in time, and the swap changed who won; Ready and the vote (3 of 3) keep the table until the clock runs out, and the picked name then counts; with "No clock" the table stands still for good (4 of 4, vote and talk). "Try again" saved every one. The phone says "Chosen", "Ready" or "Voted" all the while. With the app loop (its round 9) and look and feel |
| 11 | A talk with no clock (grace 15 s), on 3482d570, once each: every phone gone; a phone that reads the game and dies before its socket opens | Two tables that wait for good. The one player not ready loses the line last and stays away: the others come back, all ready, and nothing ends the talk (one of them taking Ready back and giving it again does). The phone that read the game and died is waited for (110 s watched). With the server loop, which has both mended on its branch, not live |
| 12 | #498 at fa8e69c4 beside main at 3482d570, HTTP/2: the deal missed; a stage missed for 5 s and 40 s; 11 reloads; a Leave as the line comes back, and one that gets through while every read hangs and the next game is dealt | Every game ended right. Back after 5 s with old connections dead, a phone shows the night in 0.4 s (main 10.4 and 10.5), the vote in 0.4 s (20.3 and 20.6), the result in 20.7 s (20.5 and 20.9): that last read still hangs twice, with the app loop. After 40 s all 8 phones are right in 0.6 s. Nobody who left saw the next game (4 leavers, and none of their phones asked for it; on acc3ed24, before the mend, 4 of 4 did). A Leave tapped as the line comes back is lost (4 of 4): "Not sent." after 10 s, a second tap leaves at once |
| 13 | Round 11's cases on the server's branch at e23c0d59, grace 15 s, once each | A phone that read the game and died is counted gone 70 s after the deal and the table goes on. The one player not ready back at 99 s: the talk stays open for them and their tap ends it. Never back: the table goes on about 15 s after the first of the others returns (5 of 6), where main stands still; once it went on at 57 s with nobody back, harmless, which is main's own rule when the ready ones are noticed missing last. Everyone gone at one moment: 55 s, as on main. A vote lost at "No clock" still holds the table (the app's part, its round 9) |
| 14 | Round 10's twelve lost taps, nobody tapping again, once each: main at 3482d570 beside #508 (30b7dc48) | Main loses 10 of 12: eight wait for the clock, two tables with "No clock" stand still. #508 loses none, each counted once: the night's choices and Ready 0.5 to 5.6 s after the line is back, Ready to vote 14 s, a vote 14 to 21 s after a 5 s cut (dead connections, with the app loop). A choose lost and then refused can be made again |
| 15 | #508 at its head 8f043930 (with #505): "Try again" while the app's own copy is out, a lost vote, a lost Ready to vote | Nothing lost, the choice counted once. While the tap is lost the phone counts it: "4 of 4 voted", "4 of 4 ready", with "Try again" above, though the server has 3 and the table waits (19 to 26 s, once each). With look and feel |
| 16 | The table's own taps as the line goes for 5 s: Leave, Play again, Start the game, main at 36785c29 | The app never sends them again by itself (5 of 5 lost). By "Try again", Leave and Play again land at tap 2 (5 of 5 each), Start only at tap 3, 27 s after the line is back (tap 2 lost 4 of 4). Never two games dealt. With the app loop |
| 17 | The held card at night (#500), a finger on "You" 1 s, 4 s and 80 ms: pairs, alone, Minion with two, one and no Werewolves, Seer; main at 36785c29 | One player at a time, two evenings: 90 of 90 holds open, 0 of 60 taps do, every card right. Again at 360 x 640 (45 of 45) and with long names (44 of 45), on main at 3c33d421. A fresh tab touched the moment its board appears misses 1 of 12, from 0.5 s on 0 of 48; the browser had handed the touch over. Five phones holding at once on this machine draw a second late, which looks like missed holds: the bench's, not counted |
| 18 | Round 14's twelve lost taps again, on main with #508 (3c33d421) | 0 of 12 lost, each counted once: it holds |
| 19 | The app loop's round 10 (#524), a lost Leave, Play again and Start: at 140eb338, then c7f5c99a; 5 s with dead connections, 40 s without network | They land by themselves, 12 of 12, 0.7 to 10 s after the line is back, one game a Start. Not sent after the player taps to stay (6 of 6), nor a Start after the table changed (1 of 1) or the host's phone slept 75 s (3 of 3). A guest dealt in after a lost Leave was taken out at 140eb338 (2 of 2), stays in at c7f5c99a (8 of 8) |
| 20 | 120 fresh tabs, the card held the moment the board appears, main at 40df1e2a | 115 show it within 1 s; the other 5 open late, seen 1.7 to 2.0 s after the finger, none stays shut. The page is free meanwhile: this machine's drawing is behind. So round 17's miss was most likely late, not lost |
| 19b | The same at round 10's head, fdeb8be9; the player stays by Share, by opening the deck, by Play again, or as a former host | No old Leave goes out, 1 of 1 each; at c7f5c99a the former host's went out 8 s after the tap to stay (1 of 1). Round 19's "stays by the deck" had tapped a card: the bench now checks that the deck opened. Reads that hang and a socket 8 s late together: the old Leave goes, 2 of 2, a price the app loop accepts |
| 21 | The end board's line on your own card (#519), checked for every player against `reckon.py` | Right so far for cards that stayed and for one swap; more swaps and a Doppelganger are next |
| 22 | The host's phone away about 100 s in the lobby, the next player hosts and opens the deck, the host is back; main at 40df1e2a, c7f5c99a, fdeb8be9 | The deck stays open on the former host's phone with the host's buttons, 5 of 5, a short cut of their own does not heal it. Their change is refused without a word, Done takes them to the table. With the app loop |
| 23 | The host plays again while two guests watch What happened, main at 40df1e2a, two tables (first seen by the fun lane) | Play again stays lit at the foot of their board and does nothing: refused 12 of 12 taps on 4 phones, nothing said. The way on is the small "Go on". Decided with look and feel: the tap becomes the step to the table |
| 24 | The same change at the app loop's 4e326bb8: the stand-in host's phone told at once, cut off meanwhile, or refused at a tap, twice each | The deck closes by itself, 6 of 6: at once, 10.3 s after the line is back (a read that hangs), 1 to 4 s after the refused tap. It does not open by itself the second time they host (2 of 2), and the returning host's own stays open (2 of 2) |
| 25 | What happened tapped 0 to 2.5 s after the host plays again, main at 40df1e2a, two tables (first seen by the fun lane) | By the rules: at once, the story opens; from 0.4 s on the phone is already at the table |
| 26 | The night's clock runs out on players about to tap, main at 40df1e2a, two tables (first seen by the fun lane) | "Ready to vote" stands where the night's button was: a tap 0.1 to 1.2 s after it comes marks them ready, 8 of 8; a finger down before the end and up after it does not, 2 of 2. With touch and motion. A choice picked but not confirmed is lost, "You did nothing." (6 of 6); the spec is silent, a question for the owner. Confirmed 0.3 s or more before the end it counts, 9 of 9 on three tables |
| 27 | A finger on the card from 2 s before the night to 0.3 to 12 s into it, main at 40df1e2a without isolation headers, 6 tables (the fun lane saw an error in the app there on slow phones, 3 times) | No error, 12 of 12 holds, with the screens some seconds behind; nor with the headers and on the JavaScript build, 3 tables and 6 holds each; nor on phones slowed 4 times, 19 of 19 holds that began in time. Not repeated; the fun lane is asked what differed |
| 28 | Eight players, one game each at 411 x 915, 360 x 780 and 360 x 640, main at 40df1e2a | Every card, vote and result right on all eight phones. The end board opens on the hanged player and the votes, as designed: at 360 x 780 the top row is hidden, at 360 x 640 two rows, the winning Werewolf among them, and the next two names are cut by the banner on the guests' phones. Players of the fun lane missed them. With look and feel |
| 29 | The finger lost while it holds the card, the page put away or out of focus, main at 40df1e2a (with #520) beside 3c33d421 (without) | The next hold opens the card within 1 s 25 of 26 times, without the fix 0 of 28. With the finger down until the card is up: 53 of 53, none slower than 1.7 s here. It holds |
| 30 | The open deck once more, on main at 8f982154 (#560): told at once; a deck picked on a dead line as the first host returns | The deck closes, the table shows the new host, the pick is not saved in the 25 s after (2 of 2). It holds |

Faults of the bench that looked like the game's: on a busy machine the picture comes seconds after the words, so a
card tapped by its words alone was not drawn yet and the tap was lost; the bench now waits for the picture.

How the line is cut decides the numbers (`tool/playtest/line.py`): old connections dead for good (`deal_cut_`,
`deal_quiet_`), going on after a short drop (`deal_kept_`), or dropped by the browser on a new network, as Chrome does
(`deal_moved_`). `set_offline` alone cuts nothing that is open. A door to the server is checked before a round: which
HTTP it speaks, and that it keeps idle connections as the server does.

## Still unplayed

The Android app; a real iPhone; a phone locked mid-choice; text at 1.6 on a real phone.
