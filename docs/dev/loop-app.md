# The app loop's log

The log of the loop that makes the app itself quicker and steadier for players at a table, with
its look, words and rules unchanged. How a round is run: [`loop.md`](loop.md).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A read unanswered while the phone slept is asked again on coming back (`askAgain`); a socket still opening is replaced | 10.2 s to the game | 0.1 s | Reads are single-flight: a new one joins the dead one. Asking every read again sent a healthy one twice, so only one out for over 2 s is. Not tried on a real phone. |
| 2 | The service worker downloads only the build the phone runs (`mvNoteBuild`), with `no-cache` | First open after a deploy 5.0 s; first visit 5.97 MB | 3.4 s; 3.75 MB | Every deploy changes both builds, and the first open after one waits at most 4 s for the worker. A phone's very first open still gets both. |
| 3 | A tap as the hour's sign-in runs out is told what became of it (`AuthInterceptor`) | "Not sent." shown in 0 of 2 | 2 of 2 | An access token lasts 60 minutes, so a long evening meets it about hourly on each phone. |
| 4 | The phone asks ahead for the addresses its next taps go to (`askAhead`) | First tap of each kind 323 to 344 ms | 169 to 190 ms | Every game's addresses are new. `just phone-frames` cannot see it: Playwright answers the browser's question itself. Costs three or more small requests a game. Safari not measured. |
| 5 | A phone Safari refused to keep awake asks again after each touch (`PluginWakelockService`) | Kept awake in 0 of 3 after a reload | 2 of 2, from the first touch | Safari allows it only soon after a touch; Chromium always does, so test it in WebKit. A phone nobody touches after a reload still sleeps. Not tried on a real iPhone. |
| 6 | The network's return or change reopens the socket at once (`reopenOnNetworkReturn`); one still opening is really given up (`LiveWebSocketChannel`) | A deal seen after about 33 s | 0.2 to 1.1 s | A dead socket looks open. Chrome opens no second socket to an address while a first is opening, and the package closes one only once open (`hung_socket.test.cjs` holds it). Not tried on a real phone. |
| 7 | Play again moves a phone whose game has not loaded (`_seatBackAtTable`) | 15.5 to 28.7 s | 0.4 to 0.5 s | The table's code comes from the seat, not the first `/me/`. An event that threw cost only itself. |
| 8 | What a dead connection missed comes on the new socket, not by reads: its address says where the phone is (`at=`), and the view it brings is the first load too | A deal or vote seen 10.3 to 11.3 s after the network is back; 19.0 to 23.0 s after a silent cut | 0.4 to 0.8 s; 10.7 to 13.6 s | Over HTTP/2 every read shares the dead connection, which Chrome gives up after 10 s; a socket has its own. A phone told late of its game (`DealHeard`) does not know the stage until the game says it. A lobby read can be older than the word it crossed. Not tried on a real phone. |
| 9 | A tap without an answer goes again by itself until the server has it or its stage or turn is over (`TapSending`), with no last try | After 40 s without network, never sent again (30 of 30): a table without a clock stood still | In 0.2 to 12.8 s after the network is back | A repeat over HTTP/2 shares the dead connection until Chrome gives it up (about 10 s), so after a 5 s cut a tap is no sooner in than before (5 to 22 s), only surely. The server must take copies as one: `chosen`, `asked`. Not tried on a real phone. |
| 10 | The table's own taps, Leave, Play again and Start, go again by themselves too (`TableSendings`, on the engine of round 9, `Resending`) | 15 of 48 reached the server; after 40 s without network 0 of 24, and "Not sent." stood | 48 of 48; the screen moved 0.4 to 15.8 s after the network is back | A copy may meet another table than the one tapped on: a Start reads the lobby first and deals only the same players, host and settings. A refused repeat has no code: read the table, never the words. A tap to stay ends a Leave once told lost, but a copy already out cannot be called back: if it lands, the phone goes where the server says. A phone can sleep in the middle of a copy: ask the clock right before the write. Chrome holds a repeat up to 10 s on the dead connection, as in round 9. Not tried on a real phone. |
| 11 | "Try again" after a new name that failed sends it again (`AuthNotifier._kept`); what the server says late of a replaced sign-in changes nothing saved (`AuthInterceptor`) | "Try again" after a failed new name sent nothing, 0 of 3 ways in; a renewal of the old sign-in landing after the new account wrote over it | 3 of 3, after three failures each; the new account stays | The failure forgot whose account the device still held, and the guard of a saved account refused in silence. Staying signed in while the name is out was tried: a phone that woke meanwhile renewed the old sign-in over the new one. Widget tests only; not tried on a real phone. |

## Candidates

Ranked by how often a table meets it and how badly it hurts. "Tried": seen on the release app with the real
server, Chromium, in round 6. "Read": seen in the code or in reports only.

1. **What a newcomer downloads before sitting down.** Tried: 3.0 MB before the join screen can be used, 3.9 s at
   9 Mbit/s, 8.9 s at 3, 15.5 s at 1.6 (150 ms delay, processor slowed 4x, brotli, median of 5). `skwasm.wasm`
   (1.43 MB, Flutter's drawing engine) and `main.dart.wasm` (1.16 MB) are 87% of it; fonts 0.13, the opening picture
   0.11, `Icon-192.png` 0.08 MB. The role pictures (0.84 MB) already wait until the join screen is up. Asking for the
   fonts and picture early does not help: 3.85, 9.1 and 16.0 s. Only fewer bytes will: code the join screen does not
   need, split off and fetched behind it (not tried; a later screen must never wait for it), and a lighter icon.
2. **A network that goes silent and the browser says nothing** (signal lost with the bars still up; perhaps an iPhone
   leaving Wi-Fi, which no one has tried). Since round 8 only noticing it is left: two and a half beats, 8 to 13 s. A
   shorter beat would cost living lines that stand still for a while.
3. **The table's own taps** (Start the game, settings, Play again) still make two trips the first time at each table,
   and in Safari again after about 10 minutes (its known limit, not tried here); so does the note that the night was
   seen, which nobody waits for. `askAhead` would cover them. The app and its API on one address (#270) would spare
   every question and make `askAhead` do nothing by itself; an earlier try broke the live app (#66). Read.
4. **Back after about a minute with no network, the phone stays at the table though the game is on.** Tried: 7.4 s.
   The lobby read says so at once, but `askWhere` joins a `/me/table/` read that is waiting for its next try, up to
   10 s away. The same wait holds any read that has failed a few times: the network's return should end it.
5. **A repeat goes the same dead way.** Over HTTP/2 a tap sent again, and a read, share the dead connection for up to
   10 s, and a vote after a pick can meet it twice (22 s). Round 8's saved runs: a request in the browser's other
   credentials mode takes a new connection, but only one without an `Authorization` header is quick (0.09 s).
   It would take a sign-in outside that header, server side too.
6. **A reload with no network, the evening the app was first opened.** Tried: the browser's own error page. The worker
   keeps `index.html`, but the address `/` only from the second opening on (this last part read, not tried).
7. **02 shows no sign of waiting** while only its reads tell of a deal it missed; **the end board** still needs a
   read for its results after a cut. Read.
8. **After a deploy at 1.6 Mbit/s** (not at 3) one build alone still takes the worker over 4 s: the old build opens,
   then reloads. Tried in round 2.
9. **The Android app hears nothing of the network** (`network_returns_stub.dart`): it needs a plugin. Read.
10. **When the sign-in runs out**, the first request takes three trips (refused, renewed, sent again). `AuthRepository`
   renews one about to end only at start (`renewBefore`); doing so while the phone is idle would spare a tap it. On a
   dead network, requests queued behind a failed renewal each try their own in turn, up to 10 s each. One that finds
   the sign-in renewed by another, and is refused with the new one too, ends as a bare 401 (`AuthInterceptor`).
   Read; the last reproduced once by hand in review, very rare.
11. **A connection that dies before its first beat is never noticed**: the silence watch starts at the first beat.
   Seen in four random widget-test runs. Idea: a default beat until the server has told its own.
12. **With a server that ignores `at`, a second deal can be missed**: `_askWhereIfMoved` asks once per table status.
   Seen in one such run.
13. **A second, different choose can be shown as taken** (a reload while the first is still on its way): the server
   answers a repeat 200 without saying which picks it holds. Nothing acts twice. Seen in a random widget-test run.
14. **Leave, then back from a second phone, while the first phone's Leave has no answer**: the first can stand on 02
   until `/me/table/` answers. Read.
15. **In Chrome a tap nobody answers waits 20 s, not 10.** `dio_web_adapter` 2.2.2 allows a request connect plus receive
   time, and its own 10 s connect timer stops when a body starts to go up; a GET, with none, still ends at 10 s. The
   server's limits are set for the 10 s (`backend/apps/core/channel_layer.py`). Read in the package, not timed.
16. **Two tabs, a new name in each at once**: the later answer replaces the other's account. And a phone left with one
   account's tokens under another's name (the renewal above, before round 11) is asked for by the tokens until it takes
   a new name. The opening's own renewal
   (`tryRestoreSession`) has the hole round 11 closed in `AuthInterceptor`: it can save the old account's tokens over
   one another tab made meanwhile. Seen in tests only.
17. **Leave, then back at the same table, while a copy of that Leave is still on its way**: it takes the player out
   again. The phone that left stops sending when it sits down, but cannot call back a copy already out; a second
   phone of the same player does not stop the first one at all. The server would have to know which sitting a Leave
   is for. Read.
18. **The settings the host changed on a line that dropped** wait for "Try again"; they do not go by themselves. Read.
19. **Left the end board, and the host plays again before `/me/table/` has answered**: the phone can stand on 02 at a
   table it left (`_seatBackAtTable`). Tried in a widget test. Waiting for the read whenever one is out breaks a rule
   (`table_moves_on_test.dart`: a read already out must not hold play again back): it must know that this player left.

Healthy when tried: a reload in every phase (the same screen in 1.6 to 2.6 s), a second tab (0.3 s), a phone asleep
for 10 or 40 s while its network changes (the vote 0.3 s after waking), leaving and coming back by the link, 700 ms
each way (card in 2.4 s). A link opened after the deal shows the ordinary join screen; tapping Join there: not tried.

Smaller, or not a player's:

- The game reads a 429 as the server's no (`ChooseAnswer.fromStatus`), the lobby as "Not sent."
  (`serverAnswered`). The game's endpoints have no limit of their own today.
- No test fails if the app's own switch for `askAhead` (`authenticatedClient`, on the web only) is turned off;
  a count of `OPTIONS` in `just web-smoke` would hold it.
- "Play again" heard while `/me/table/` itself is out, asked before it and answered after it, still leaves the old end
  board until a beat (tried in a widget test in round 7's review; two answers must cross). And three conditions of
  `_seatBackAtTable` can be removed with no test failing: `_playingAgain`, `!_named`, and a deal heard first.
- Start-up and dropped frames (#11, #271): they need numbers from real phones first. On a first visit the fonts, the
  font list and the opening picture are asked for one after another once the code is in (candidate 1).
  `Figtree-Regular.ttf` is asked for twice, the second time answered "unchanged" (the Roboto alias in `pubspec.yaml`);
  removing that was not tried.
- Not looked at yet: memory over several games, and the app with a screen reader. Safari itself can be driven here
  (Playwright's WebKit), which no check does.
- #370 looks fixed by #388 and is still open.
