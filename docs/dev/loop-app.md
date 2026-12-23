# The app loop's log

The log of the loop that makes the app itself quicker and steadier for players at a table, with
its look, words and rules unchanged. How a round is run: [`loop.md`](loop.md).

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A read left unanswered while the phone was put away is asked again as it comes back (`AuthenticatedClient.askAgain`); a socket still opening from before is replaced too (`ReconnectingWebSocket.verify`) | A deal during the sleep, with such a read unanswered: in the game 10.2 s after coming back (a widget test with the app's own 10 s wait, timed once by hand; the kept test asks for under 0.3 s) | 0.1 s, the same as with no read out | Most reads are single-flight, so what is asked on coming back joined the dead one; at 02 the lobby's events, the deal too, are held back until it ends. Asking every read again sent a healthy one twice (`where_asked_test.dart` caught it), so only one out for over 2 s is. Not tried on a real phone: how often one wakes to a dead read is not known. |

## Candidates

- A `/me/` read that fails after the socket brought a newer view still marks the game as failing and reads
  again (#361). Seen in the code (`LiveGameNotifier._fetchOnce`), not yet shown by a test.
- A network that changes while the phone stays awake leaves the same dead reads for 10 s. The socket opening
  again says the network is back and could call `askAgain`; a first opening must not (it would read twice).
- The phone does not yet send `asked`, which the server already takes (#16).
- Start-up and dropped frames (#11, #271): they need numbers from real phones first.
- #370 looks fixed by #388 and is still open.
