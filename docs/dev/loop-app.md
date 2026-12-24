# The app loop's log

The log of the loop that makes the app itself quicker and steadier for players at a table, with
its look, words and rules unchanged. How a round is run: [`loop.md`](loop.md).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A read left unanswered while the phone was put away is asked again as it comes back (`AuthenticatedClient.askAgain`); a socket still opening from before is replaced too (`ReconnectingWebSocket.verify`) | A deal during the sleep, with such a read unanswered: in the game 10.2 s after coming back (a widget test with the app's own 10 s wait, timed once by hand; the kept test asks for under 0.3 s) | 0.1 s, the same as with no read out | Most reads are single-flight, so what is asked on coming back joined the dead one; at 02 the lobby's events, the deal too, are held back until it ends. Asking every read again sent a healthy one twice (`where_asked_test.dart` caught it), so only one out for over 2 s is. Not tried on a real phone: how often one wakes to a dead read is not known. |
| 2 | The service worker downloads only the build the phone runs, WebAssembly or JavaScript (the page notes which: `mvNoteBuild`), and asks for it with `no-cache`, so what a first visit just loaded is not sent again | First open after a deploy, time to the new build's first picture: 5.0 s at 9 Mbit/s; at 3 Mbit/s the old build at 5.0 s, then a reload into the new one at 8.8 s; at 1.6 Mbit/s the same, at 14.2 s. 2.25 MB sent. First visit: 5.97 MB | 3.4 s; 5.8 s with no second load; at 1.6 Mbit/s still both, the new one at 8.7 s. 1.19 MB sent. First visit: 3.75 MB | Every deploy changes both builds (the commit is compiled in), and the first open after one waits for the worker's install, at most 4 s, before it loads anything. Measured with Chromium on a release build, its line slowed in the server (150 ms delay, brotli), median of 5 opens (3 at 1.6 Mbit/s), lowest to highest under 0.4 s apart after a deploy; at 9 Mbit/s about 0.3 s of the gain is the machine, quieter the second time (a plain return went from 1.7 to 1.4 s). `just web-smoke` now counts the code sent. A phone's first open after this change still gets both: nothing is noted yet. |
| 4 | The phone asks ahead for the addresses its next taps go to (`AuthenticatedClient.askAhead`, called as each stage opens): a browser asks the server for permission before the first request to each address, and a game's addresses are new every game | The first Ready, night action and vote of a game: two trips each, 325, 344 and 323 ms from leaving the phone to answered at 150 ms a trip; a second tap on the same address one, 171 to 173 ms | One trip each: 171, 190 and 169 ms | In every game, for every player. Counted in a small proxy before the real server, with the release app in Chromium playing a bot game (Ready and the action in two passes a side, at most 6 ms apart; the vote in one, as the bench lost its second pass at the talk on both sides); the 150 ms is set by hand, so the trips are the finding, not the milliseconds. `just phone-frames` cannot see it: Playwright answers the browser's question itself. How long a real trip is, and what Safari does, was not measured. It costs each phone three or more small requests a game (an address is asked for again after 5 minutes; each looks up the player, nothing else), and in the test every seat asks the same at the same moments, whatever its role. |
| 6 | The app hears the network return, or change to another one (the browser's `online`, and `navigator.connection` in Chrome on Android), and opens the socket again at once (`reopenOnNetworkReturn`); reads left on the old network are asked again too | The network changes under an awake phone, which goes on showing the old screen. Host deals 3 s later: card 33.5 s after the deal. Vote opens: seen 33.0 s later. No network for 5, 20 or 60 s with a deal in it: card 31.9, 16.9 and 7.4 s after the network is back | 0.8 s, the same as with a good network; 0.2 s; 1.0, 0.9 and 7.4 s. Wi-Fi to mobile data told by `navigator.connection` alone: 33.9 to 0.8 s | A socket on a network the phone has left looks open until the app has heard nothing for two and a half beats (37 s). Measured with Chromium on a release build against the real server, through a proxy that lets the old connections go silent; one run each. Computers' Chromium does not say which kind of network it is on, so that one had a stand-in. Not tried on a real phone. A server restart was already healthy (1.9 s after it is back). |

## Candidates

Ranked by how often a table meets it and how badly it hurts. "Tried": seen on the release app with the real
server, Chromium, in round 6. "Read": seen in the code or in reports only.

1. **What a newcomer downloads before sitting down.** Tried: 3.0 MB before the join screen can be used, 3.9 s at
   9 Mbit/s, 8.9 s at 3, 15.5 s at 1.6 (150 ms delay, processor slowed 4x, brotli, median of 5). `skwasm.wasm`
   (1.43 MB, Flutter's drawing engine) and `main.dart.wasm` (1.16 MB) are 87% of it; fonts 0.13, the opening picture
   0.11, `Icon-192.png` 0.08 MB. The role pictures (0.84 MB) already wait until the join screen is up. Asking for the
   fonts and picture early does not help: 3.85, 9.1 and 16.0 s. Only fewer bytes will: code the join screen does not
   need, split off and fetched behind it (not tried; a later screen must never wait for it), and a lighter icon.
2. **"Play again" is lost while the game's first `/me/` is out**, and it stops a player: a phone opens or reloads at
   the end board, someone taps Play again before that read answers, and the phone stays on the end board without
   asking for its table. In `live_game_events.dart`, `apply` runs `_seatBackAtTable()` before its check for a game
   not loaded yet, and that reads `_game`, which throws while loading. Seen in a probe by another session; here
   read. A first `/me/` that failed probably throws too, and the next beat may bring the phone back: neither tried.
   #478's test of events heard twice leaves this case out (the comment on `_gameDifferences`): the fix removes that filter.
3. **A network that goes silent and the browser says nothing** (signal lost with the bars still up; perhaps an iPhone
   leaving Wi-Fi, which no one has tried). Tried: 10 s of silence with a deal in it, card 27.0 s after the signal is
   back; up to 37 s. Noticing a missed beat sooner than two and a half would shorten it.
4. **The table's own taps** (Start the game, settings, Play again) still make two trips the first time at each table,
   and in Safari again after about 10 minutes (its known limit, not tried here); so does the note that the night was
   seen, which nobody waits for. `askAhead` would cover them. The app and its API on one address (#270) would spare
   every question and make `askAhead` do nothing by itself; an earlier try broke the live app (#66). Read.
5. **Back after about a minute with no network, the phone stays at the table though the game is on.** Tried: 7.4 s.
   The lobby read says so at once, but `askWhere` joins a `/me/table/` read that is waiting for its next try, up to
   10 s away. The same wait holds any read that has failed a few times: the network's return should end it.
6. **Reads and taps on connections the phone has left.** Tried, with a browser that goes on using them (Chrome is
   said to drop them): card 63.4 s after the deal before round 6, 17.3 s now.
7. **A reload with no network, the evening the app was first opened.** Tried: the browser's own error page. The worker
   keeps `index.html`, but the address `/` only from the second opening on (this last part read, not tried).
8. **After a deploy at 1.6 Mbit/s** (not at 3) one build alone still takes the worker over 4 s: the old build opens,
   then reloads. Tried in round 2.
9. **The Android app hears nothing of the network** (`network_returns_stub.dart`): it needs a plugin. Read.
10. **When the sign-in runs out**, the first request takes three trips (refused, renewed, sent again). `AuthRepository`
   renews one about to end only at start (`renewBefore`); doing so while the phone is idle would spare a tap it. On a
   dead network, requests queued behind a failed renewal each try their own in turn, up to 10 s each. One that finds
   the sign-in renewed by another, and is refused with the new one too, ends as a bare 401 (`AuthInterceptor`).
   Read; the last reproduced once by hand in review, very rare.
11. **A `/me/` read that fails after the socket brought a newer view** marks the game as failing and reads again
    (#361, `LiveGameNotifier._fetchOnce`); the next try, a second later, clears it. Read.

Healthy when tried: a reload in every phase (the same screen in 1.6 to 2.6 s), a second tab (0.3 s), a phone asleep
for 10 or 40 s while its network changes (the vote 0.3 s after waking), leaving and coming back by the link, 700 ms
each way (card in 2.4 s). A link opened after the deal shows the ordinary join screen; tapping Join there: not tried.

Smaller, or not a player's:

- The game reads a 429 as the server's no (`ChooseAnswer.fromStatus`), the lobby as "Not sent."
  (`serverAnswered`). The game's endpoints have no limit of their own today.
- No test fails if the app's own switch for `askAhead` (`authenticatedClient`, on the web only) is turned off;
  a count of `OPTIONS` in `just web-smoke` would hold it.
- The phone does not yet send `asked`, which the server already takes (#16).
- Start-up and dropped frames (#11, #271): they need numbers from real phones first.
- #370 looks fixed by #388 and is still open.
