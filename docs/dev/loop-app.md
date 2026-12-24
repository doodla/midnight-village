# The app loop's log

The log of the loop that makes the app itself quicker and steadier for players at a table, with
its look, words and rules unchanged. How a round is run: [`loop.md`](loop.md).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A read left unanswered while the phone was put away is asked again as it comes back (`AuthenticatedClient.askAgain`); a socket still opening from before is replaced too (`ReconnectingWebSocket.verify`) | A deal during the sleep, with such a read unanswered: in the game 10.2 s after coming back (a widget test with the app's own 10 s wait, timed once by hand; the kept test asks for under 0.3 s) | 0.1 s, the same as with no read out | Most reads are single-flight, so what is asked on coming back joined the dead one; at 02 the lobby's events, the deal too, are held back until it ends. Asking every read again sent a healthy one twice (`where_asked_test.dart` caught it), so only one out for over 2 s is. Not tried on a real phone: how often one wakes to a dead read is not known. |
| 2 | The service worker downloads only the build the phone runs, WebAssembly or JavaScript (the page notes which: `mvNoteBuild`), and asks for it with `no-cache`, so what a first visit just loaded is not sent again | First open after a deploy, time to the new build's first picture: 5.0 s at 9 Mbit/s; at 3 Mbit/s the old build at 5.0 s, then a reload into the new one at 8.8 s; at 1.6 Mbit/s the same, at 14.2 s. 2.25 MB sent. First visit: 5.97 MB | 3.4 s; 5.8 s with no second load; at 1.6 Mbit/s still both, the new one at 8.7 s. 1.19 MB sent. First visit: 3.75 MB | Every deploy changes both builds (the commit is compiled in), and the first open after one waits for the worker's install, at most 4 s, before it loads anything. Measured with Chromium on a release build, its line slowed in the server (150 ms delay, brotli), median of 5 opens (3 at 1.6 Mbit/s), lowest to highest under 0.4 s apart after a deploy; at 9 Mbit/s about 0.3 s of the gain is the machine, quieter the second time (a plain return went from 1.7 to 1.4 s). `just web-smoke` now counts the code sent. A phone's first open after this change still gets both: nothing is noted yet. |
| 3 | A tap made as the hour's sign-in runs out is told what became of it (`AuthInterceptor`): the answer to the tap sent again, or none when the sign-in could not be renewed. It was told "401" whatever had failed, which the game reads as the server's no | The vote locked with the renewal lost, or renewed and the vote then lost: 0 of 2 say "Not sent."; the lock came off with no word. Too late (409): the game not read again (`sign_in_runs_out_test.dart`, 09 with the app's own interceptor over the mock server; 3 of 3 fail) | "Not sent." and "Try again" in both, and Try again locks the same vote (kept as a test for the first); the 409 reads the game again (3 of 3 pass) | An access token lasts 60 minutes (`SIMPLE_JWT`), so a long evening meets this about once an hour on each phone, and only a bad network or a server error in that moment loses the tap: how often is not known. The lobby already read a 401 as "Not sent.", but showed that for a real refusal sent again too. |

## Candidates

- A `/me/` read that fails after the socket brought a newer view still marks the game as failing and reads
  again (#361). Seen in the code (`LiveGameNotifier._fetchOnce`), not yet shown by a test.
- A network that changes while the phone stays awake leaves the same dead reads for 10 s. The socket opening
  again says the network is back and could call `askAgain`; a first opening must not (it would read twice).
- The phone does not yet send `asked`, which the server already takes (#16).
- At 1.6 Mbit/s (not at 3) one build alone still takes the worker over 4 s: after a deploy the old build opens,
  then reloads.
- Start-up and dropped frames (#11, #271): they need numbers from real phones first.
- #370 looks fixed by #388 and is still open.
