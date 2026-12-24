# The playtest loop

Whole games played on a local server, every player a real browser, looking for what goes wrong at a table. A round
is one kind of evening nobody has checked yet. The loop finds; the owner of each part fixes.

- `tool/playtest/serve.sh` keeps a server and both web builds up; `tool/playtest/run.sh <evening>` plays one
  (`tool/playtest/evenings.py` lists them). Each phone's screens and words go to `frontend/build/playtest_table/`.
- The end is checked against `tool/playtest/reckon.py`, the rules worked out apart from the server's engine.
- Holds and motion: `just play-through`. This bench reads the screen as a screen reader does, so a hold is a tap and
  the end board skips its reveal.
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

Faults of the bench that looked like the game's: on a busy machine the picture comes seconds after the words, so a
card tapped by its words alone was not drawn yet and the tap was lost; the bench now waits for the picture.

## Still unplayed

The Android app; a real iPhone; a phone locked mid-choice; text at 1.6 on a real phone.
