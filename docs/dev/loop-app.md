# The app loop's log

The log of the loop that makes the app itself quicker and steadier for players at a table, with
its look, words and rules unchanged. How a round is run: [`loop.md`](loop.md).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A read left unanswered while the phone was put away is asked again as it comes back (`AuthenticatedClient.askAgain`); a socket still opening from before is replaced too (`ReconnectingWebSocket.verify`) | A deal during the sleep, with such a read unanswered: in the game 10.2 s after coming back (a widget test with the app's own 10 s wait, timed once by hand; the kept test asks for under 0.3 s) | 0.1 s, the same as with no read out | Most reads are single-flight, so what is asked on coming back joined the dead one; at 02 the lobby's events, the deal too, are held back until it ends. Asking every read again sent a healthy one twice (`where_asked_test.dart` caught it), so only one out for over 2 s is. Not tried on a real phone: how often one wakes to a dead read is not known. |
| 2 | The service worker downloads only the build the phone runs, WebAssembly or JavaScript (the page notes which: `mvNoteBuild`), and asks for it with `no-cache`, so what a first visit just loaded is not sent again | First open after a deploy, time to the new build's first picture: 5.0 s at 9 Mbit/s; at 3 Mbit/s the old build at 5.0 s, then a reload into the new one at 8.8 s; at 1.6 Mbit/s the same, at 14.2 s. 2.25 MB sent. First visit: 5.97 MB | 3.4 s; 5.8 s with no second load; at 1.6 Mbit/s still both, the new one at 8.7 s. 1.19 MB sent. First visit: 3.75 MB | Every deploy changes both builds (the commit is compiled in), and the first open after one waits for the worker's install, at most 4 s, before it loads anything. Measured with Chromium on a release build, its line slowed in the server (150 ms delay, brotli), median of 5 opens (3 at 1.6 Mbit/s), lowest to highest under 0.4 s apart after a deploy; at 9 Mbit/s about 0.3 s of the gain is the machine, quieter the second time (a plain return went from 1.7 to 1.4 s). `just web-smoke` now counts the code sent. A phone's first open after this change still gets both: nothing is noted yet. |
| 3 | A tap made as the hour's sign-in runs out is told what became of it (`AuthInterceptor`): the answer to the tap sent again, or none when the sign-in could not be renewed. It was told "401" whatever had failed, which the game reads as the server's no | The vote locked with the renewal lost, or renewed and the vote then lost: 0 of 2 say "Not sent."; the lock came off with no word. Too late (409): the game not read again (`sign_in_runs_out_test.dart`, 09 with the app's own interceptor over the mock server; 3 of 3 fail) | "Not sent." and "Try again" in both, and Try again locks the same vote (kept as a test for the first); the 409 reads the game again (3 of 3 pass) | An access token lasts 60 minutes (`SIMPLE_JWT`), so a long evening meets this about once an hour on each phone, and only a bad network or a server error in that moment loses the tap: how often is not known. The lobby already read a 401 as "Not sent.", but showed that for a real refusal sent again too. |
| 4 | The phone asks ahead for the addresses its next taps go to (`AuthenticatedClient.askAhead`, called as each stage opens): a browser asks the server for permission before the first request to each address, and a game's addresses are new every game | The first Ready, night action and vote of a game: two trips each, 325, 344 and 323 ms from leaving the phone to answered at 150 ms a trip; a second tap on the same address one, 171 to 173 ms | One trip each: 171, 190 and 169 ms | In every game, for every player. Counted in a small proxy before the real server, with the release app in Chromium playing a bot game (Ready and the action in two passes a side, at most 6 ms apart; the vote in one, as the bench lost its second pass at the talk on both sides); the 150 ms is set by hand, so the trips are the finding, not the milliseconds. `just phone-frames` cannot see it: Playwright answers the browser's question itself. How long a real trip is, and what Safari does, was not measured. It costs each phone three or more small requests a game (an address is asked for again after 5 minutes; each looks up the player, nothing else), and in the test every seat asks the same at the same moments, whatever its role. |
| 5 | A phone Safari refused to keep awake asks again after each touch until it is kept awake (`PluginWakelockService`), one call at a time, and lets go when the last table leaves the screen: Safari allows it only to a page touched in the last 5 seconds or so, or allowed it once before since it was loaded | The table reloaded into its seat, then touched twice: refused as it opened and not asked for again, kept awake in 0 of 3, so the phone goes to sleep by its own setting mid-game. Joined by a link, the seat 7 s in coming: refused, and not asked for again in four touches (1 of 1; 3 of 3 with a first try at this fix) | Kept awake from the first touch, 2 of 2 after a reload and 3 of 3 by the link | The app asked as the table opened and on coming back to the front, neither of which is a touch, and dropped the refusal. Measured with the release app in WebKit 26.6 (Playwright's Linux build, iPhone 14 size, the server played by `contract_samples/`), each side the same tree with only the asking again undone; Chromium always allows it (1 run), so no bench of rounds 1 to 4 could show it. Not tried on a real iPhone, where how often Safari reloads a table is not known; a phone nobody touches after a reload still sleeps, which is Safari's rule. |

## Candidates

- A `/me/` read that fails after the socket brought a newer view still marks the game as failing and reads
  again (#361). Seen in the code (`LiveGameNotifier._fetchOnce`), not yet shown by a test; the next try, a
  second later, clears it.
- The first request after the sign-in runs out takes three trips (refused, renewed, sent again). `AuthRepository`
  renews one about to end only at start (`renewBefore`); doing so while the phone is idle would spare a tap it.
  Seen in the code, not timed.
- A request that finds the sign-in already renewed by another, and is refused with the new one too, still ends as
  a bare 401 (`AuthInterceptor`): it could go on to renew. Reproduced once by hand in review; very rare.
- On a dead network, requests queued behind a failed renewal each try their own in turn, up to 10 s each.
- The game reads a 429 as the server's no (`ChooseAnswer.fromStatus`), the lobby as "Not sent."
  (`serverAnswered`). The game's endpoints have no limit of their own today.
- A network that changes while the phone stays awake leaves the same dead reads for 10 s. The socket opening
  again says the network is back and could call `askAgain`; a first opening must not (it would read twice).
- No test fails if the app's own switch for `askAhead` (`authenticatedClient`, on the web only) is turned off;
  a count of `OPTIONS` in `just web-smoke` would hold it.
- The table's own taps (Start the game, settings, Play again) still make two trips the first time at each
  table, and in Safari again after about 10 minutes (its known limit, not tried here); so does the note that the night was seen, which nobody
  waits for. `askAhead` would cover them. The app and its API on one address (#270) would spare every question
  and make `askAhead` do nothing by itself; an earlier try broke the live app (#66).
- The phone does not yet send `asked`, which the server already takes (#16).
- At 1.6 Mbit/s (not at 3) one build alone still takes the worker over 4 s: after a deploy the old build opens,
  then reloads.
- Start-up and dropped frames (#11, #271): they need numbers from real phones first. On a first visit the fonts, the
  font list and the opening picture are asked for one after another once the code is in. Asking for them in the page
  was tried and dropped: no gain at 3 Mbit/s (8.9 s before, 9.0 s after), under 0.1 s at 20 Mbit/s (2.5 to 2.4 s;
  Chromium, release build, median of 3 opens). `Figtree-Regular.ttf` is asked for twice, the second time answered
  "unchanged" (the Roboto alias in `pubspec.yaml`); removing that was not tried.
- Not looked at yet: memory over several games, and the app with a screen reader. Safari itself can be driven here
  (Playwright's WebKit), which no check does.
- #370 looks fixed by #388 and is still open.
