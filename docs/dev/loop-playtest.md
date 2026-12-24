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
| 1 | The movers on each other's cards: Robber, Troublemaker, Drunk, Insomniac | next |
| 2 | Odd endings: Minion with no Werewolf, Tanner hanged, the Hunter's pick, nobody hanged | |
| 3 | The Doppelganger as each of the 11 roles | |
| 4 | Reload in each stage, and a second tab | |
| 5 | The network gone for 5 and for 40 seconds, in each stage | |
| 6 | Someone leaves, joins late, never opens the game; the host leaves between games | |
| 7 | 3 and 10 players, long names, 360 x 640, large text | |
| 8 | Everyone taps in the same second; nobody taps; a tap as the clock runs out | |
| 9 | Five games in a row at one table, the deck and the talk's length changed between | |
| 10 | Evenings 1 to 3 again on a phone slowed 4 times, both builds | |

## Rounds

| Round | Played | Found |
|---|---|---|

## Still unplayed

The Android app; a real iPhone; a phone locked mid-choice; text at 1.6 on a real phone.
