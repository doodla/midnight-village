# The server's improvement loop

Each round, a fresh agent makes one improvement to `backend/`, proves it with a test that failed
before, and writes its line here. Trial: 5 rounds.

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A quiet connection stays open, and every ending of a connection is tidied up | With nothing to hear, a connection ended by an error after 5.0 s. One that ended by an error or was cancelled left its group places, heartbeat and presence row behind | Still open after 22 s, when the measurement stopped, and hears the next message. All three are gone however it ends; a second socket of the same player is untouched | Two libraries each had a 5 s default, and nothing kept them in order. Channels calls `disconnect` only for a phone that leaves. |
| 2 | A player dealt in who never opens the game counts as gone once the table's grace period since the deal is over | Four players, one never opens, the other three have voted, grace 2 s: a 12 s vote ended after 12.2 s; an untimed one was still open after 16.3 s, when the measurement stopped | Both end 2.0 to 2.1 s after the deal. The look, the night and the talk carry on the same way; a phone that opens within the grace period is waited for as before. The first version was too strict for a phone whose line went quiet at the deal: it now gets 40 s more, as one that drops in a game does | "Away" was only ever a phone seen leaving. The tools' own players read the game and open no socket, so reading must count as opening it. |
| 3 | A finished grace timer is not repeated, nor a count that has not changed | With one player gone past the grace period, a `/me/` read in the look, the night or the vote made 16 to 17 queries and planned 1 timer; each firing made 12 to 14 more, most under the Game lock, and outside the night sent the same count | The read makes the 7 to 8 queries and the beat the 6 it makes with everyone here, with no timer and no message. The one firing makes 1 query more, to note it is done. A lost firing, or a count that could not be sent, is still repaired | "Nothing is pending" was read as "it was lost". A repair must be able to tell done from lost. |
| 4 | A tap that worked is answered as done, even when its message to the table cannot be sent | With every send failing, a deal, a settings change, a join and both kinds of leave happened and answered 500: the phone says "Not sent." and a second deal is refused. Each sent its last message by itself: 4 round trips to Redis, which the tap budget left out | The same five answer 200 or 201, once the send has failed (a silent Redis still delays them), and phones catch up within two beats, about 30 s: a beat goes out before it reads the table's new number. 2 round trips each, counted. A test fails if anything but the after-commit effects sends to a group | The rule was written down, but five places predated it and only a comment in the cost tool said so. An exception noted in a tool is a fault nobody has listed. |
| 5 | A Redis that connects and never answers costs a tap, or a socket closing, one bounded wait | Every try to send waited out the 8 s the listener needs: a settings change took 8.0 s, a join 16.1 s, a deal or the last vote 32.1 s, all done and answered as done, but the app gives up at 10 s. Four phones' game sockets took 48.2 s to close | The same script: 4.0, 5.1, 7.1 and 7.0 s, and 9.2 s for the four sockets. With 9 practice players, who each send inside the tap, a deal takes 8.2 s: the waits that run out take 8 s at most from one request, however many it sends. What it sends once most of that is gone gets a short try only: phones catch up on a missed stage by the beat, on a missed count at the next event or read. A slow Redis that answers still carries the message, in order: at 0.5 s a round trip, 2.0 s on a new connection, as before | One limit served two jobs: hearing nothing is normal for a listener and a fault for a send. A limit on each try is no limit on a tap: count what one request waits in all, and measure the table that sends the most, not the one in the budget file. |
| 7 | A server told to stop ends, with sockets open. Round 1 caused this fault | Four players, a game and a lobby socket each, Redis answering: the server never ended (still running at 20 s, when the measurement stopped); before round 1 it ended in 0.4 s. With a silent Redis it took 4.5 to 4.7 s | It ends in 0.7 to 0.9 s, and in 1.6 to 1.8 s with a silent Redis; a tap still being answered then can hold it for 8 s at most. Answering, every presence row is taken out and the players are marked away; silent, the game's rows stay, and the stored check marks them away once they are stale (40 s). The phones are cut off at once, as before, and connect again; the messages that could not go out are one line each in the log | Round 1 made a cancelled connection tidy up, and tidying up sends from a thread that waits for the event loop. The loop ends as soon as the first connection has finished, and a wait on a loop that has ended never returns. A real server with sockets open had never been stopped in a test. The first version of that test missed the fault in half its runs: it now holds the race open, and says so if it did not happen |

## Candidates

Real faults found and not taken. None is reproduced yet.

- A leave decides who is the owner and who is a member before it locks the table (`LobbyLeaveView` in
  `backend/apps/core/views.py`). A guest leaving as the last other person closes the table gets a
  500; one who is made the owner at that moment could leave a table whose owner is not at it. Quite
  sure, from reading; rare. Idea: lock first, then look.
- In the talk a grace timer whose stored row is gone (the process died between the commit and the
  scheduling) is not planned again: `ensure_timers` plans them in the night and the vote only, and the
  sweep needs the row. With no clock on the talk it then waits for a phone that left until someone taps
  "ready" again or the host moves on (`backend/apps/onuw/recovery.py`). Sure, from reading; rare.
- A socket that opens while Redis does not answer waits up to 8 s to join its table's group
  (`group_add` in `backend/apps/core/consumers.py` and `backend/apps/onuw/consumers.py`): round 5
  bounded the send and the leave only. Sure, from reading; rare. Idea: the same `Patience`, once it is
  known what the phone does with a refused socket.
- The night2 model (`docs/dev/models/night2`) starts with every phone connected, so it has no player who
  never opens the game. `docs/dev/models/README.md` asks for a model change when a presence path changes.
- The grace period is measured on the instance's clock, not the database's
  (`register_connection` and `opened_by_reading` in `backend/apps/onuw/game_presence.py`), so two
  instances can disagree for a moment about who is gone. Sure, small.
