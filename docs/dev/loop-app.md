# The app loop's log

The log of the loop that makes the app itself quicker and steadier for players at a table, with
its look, words and rules unchanged. How a round is run: [`loop.md`](loop.md).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A read left unanswered while the phone was put away is asked again as it comes back (`AuthenticatedClient.askAgain`); a socket still opening from before is replaced too (`ReconnectingWebSocket.verify`) | A deal during the sleep, with such a read unanswered: in the game 10.2 s after coming back (a widget test with the app's own 10 s wait, timed once by hand; the kept test asks for under 0.3 s) | 0.1 s, the same as with no read out | Most reads are single-flight, so what is asked on coming back joined the dead one; at 02 the lobby's events, the deal too, are held back until it ends. Asking every read again sent a healthy one twice (`where_asked_test.dart` caught it), so only one out for over 2 s is. Not tried on a real phone: how often one wakes to a dead read is not known. |
| 2 | The service worker downloads only the build the phone runs, WebAssembly or JavaScript (the page notes which: `mvNoteBuild`), and asks for it with `no-cache`, so what a first visit just loaded is not sent again | First open after a deploy, time to the new build's first picture: 5.0 s at 9 Mbit/s; at 3 Mbit/s the old build at 5.0 s, then a reload into the new one at 8.8 s; at 1.6 Mbit/s the same, at 14.2 s. 2.25 MB sent. First visit: 5.97 MB | 3.4 s; 5.8 s with no second load; at 1.6 Mbit/s still both, the new one at 8.7 s. 1.19 MB sent. First visit: 3.75 MB | Every deploy changes both builds (the commit is compiled in), and the first open after one waits for the worker's install, at most 4 s, before it loads anything. Measured with Chromium on a release build, its line slowed in the server (150 ms delay, brotli), median of 5 opens (3 at 1.6 Mbit/s), lowest to highest under 0.4 s apart after a deploy; at 9 Mbit/s about 0.3 s of the gain is the machine, quieter the second time (a plain return went from 1.7 to 1.4 s). `just web-smoke` now counts the code sent. A phone's first open after this change still gets both: nothing is noted yet. |
| 5 | A phone Safari refused to keep awake asks again after each touch until it is kept awake (`PluginWakelockService`), one call at a time, and lets go when the last table leaves the screen: Safari allows it only to a page touched in the last 5 seconds or so, or allowed it once before since it was loaded | The table reloaded into its seat, then touched twice: refused as it opened and not asked for again, kept awake in 0 of 3, so the phone goes to sleep by its own setting mid-game. Joined by a link, the seat 7 s in coming: refused, and not asked for again in four touches (1 of 1; 3 of 3 with a first try at this fix) | Kept awake from the first touch, 2 of 2 after a reload and 3 of 3 by the link | The app asked as the table opened and on coming back to the front, neither of which is a touch, and dropped the refusal. Measured with the release app in WebKit 26.6 (Playwright's Linux build, iPhone 14 size, the server played by `contract_samples/`), each side the same tree with only the asking again undone; Chromium always allows it (1 run), so no bench of rounds 1 to 4 could show it. Not tried on a real iPhone, where how often Safari reloads a table is not known; a phone nobody touches after a reload still sleeps, which is Safari's rule. |

## Candidates

- A `/me/` read that fails after the socket brought a newer view still marks the game as failing and reads
  again (#361). Seen in the code (`LiveGameNotifier._fetchOnce`), not yet shown by a test.
- A network that changes while the phone stays awake leaves the same dead reads for 10 s. The socket opening
  again says the network is back and could call `askAgain`; a first opening must not (it would read twice).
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
