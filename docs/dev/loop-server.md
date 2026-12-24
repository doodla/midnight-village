# The server's improvement loop

Each round, a fresh agent makes one improvement to `backend/`, proves it with a test that failed
before, and writes its line here.

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A quiet connection stays open, and every ending of a connection is tidied up | With nothing to hear, a connection ended by an error after 5.0 s. One that ended by an error or was cancelled left its group places, heartbeat and presence row behind | Still open after 22 s, when the measurement stopped, and hears the next message. All three are gone however it ends; a second socket of the same player is untouched | Two libraries each had a 5 s default, and nothing kept them in order. Channels calls `disconnect` only for a phone that leaves. |
| 2 | A player dealt in who never opens the game counts as gone once the table's grace period since the deal is over | Four players, one never opens, the other three have voted, grace 2 s: a 12 s vote ended after 12.2 s; an untimed one was still open after 16.3 s, when the measurement stopped | Both end 2.0 to 2.1 s after the deal. The look, the night and the talk carry on the same way; a phone that opens within the grace period is waited for as before. The first version was too strict for a phone whose line went quiet at the deal: it now gets 40 s more, as one that drops in a game does | "Away" was only ever a phone seen leaving. The tools' own players read the game and open no socket, so reading must count as opening it. |
| 3 | A finished grace timer is not repeated, nor a count that has not changed | With one player gone past the grace period, a `/me/` read in the look, the night or the vote made 16 to 17 queries and planned 1 timer; each firing made 12 to 14 more, most under the Game lock, and outside the night sent the same count | The read makes the 7 to 8 queries and the beat the 6 it makes with everyone here, with no timer and no message. The one firing makes 1 query more, to note it is done. A lost firing, or a count that could not be sent, is still repaired | "Nothing is pending" was read as "it was lost". A repair must be able to tell done from lost. |
| 4 | A tap that worked is answered as done, even when its message to the table cannot be sent | With every send failing, a deal, a settings change, a join and both kinds of leave happened and answered 500: the phone says "Not sent." and a second deal is refused. Each sent its last message by itself: 4 round trips to Redis, which the tap budget left out | The same five answer 200 or 201, once the send has failed (a silent Redis still delays them), and phones catch up within two beats, about 30 s: a beat goes out before it reads the table's new number. 2 round trips each, counted. A test fails if anything but the after-commit effects sends to a group | The rule was written down, but five places predated it and only a comment in the cost tool said so. An exception noted in a tool is a fault nobody has listed. |
| 5 | A Redis that connects and never answers costs a tap, or a socket closing, one bounded wait | Every try to send waited out the 8 s the listener needs: a settings change took 8.0 s, a join 16.1 s, a deal or the last vote 32.1 s, all done and answered as done, but the app gives up at 10 s. Four phones' game sockets took 48.2 s to close | The same script: 4.0, 5.1, 7.1 and 7.0 s, and 9.2 s for the four sockets. With 9 practice players, who each send inside the tap, a deal takes 8.2 s: the waits that run out take 8 s at most from one request, however many it sends. What it sends once most of that is gone gets a short try only: phones catch up on a missed stage by the beat, on a missed count at the next event or read. A slow Redis that answers still carries the message, in order: at 0.5 s a round trip, 2.0 s on a new connection, as before | One limit served two jobs: hearing nothing is normal for a listener and a fault for a send. A limit on each try is no limit on a tap: count what one request waits in all, and measure the table that sends the most, not the one in the budget file. |
| 6 | A phone notices a dead line in about 13 s, not 38 | A phone drops a line after two and a half silent beats, and a beat came every 15 s. A line that died just after a beat was noticed after 37.0 s and back at 38.1 s | Noticed after 12.0 s and back at 13.1 s. The phone hears a frame every 5 s; the database work stays at every 15 s, so in one minute of an open socket the database and Redis are asked exactly as often as before. Frames go from 4 a minute to 12. A phone that says where it was as its socket opens again is sent its own view, or the deal it missed, on that socket: no read has to get through first | One rhythm served two jobs: telling the phone the line is alive, which costs nothing, and refreshing its row, which does. The app is told the pace, so its code stays as it is, but two of its limits follow the pace: a phone back after more than 6 s of quiet reopens its line (was 18), and an opening held longer than 12.5 s is tried again (was 37.5). |

## Candidates, worst first

What most often goes wrong or is slow for players, on the server's side. "Measured" and "run" were seen
happen; "read" is from the code only. Ranked again after round 6.

1. **A tap that asks the server takes about 0.7 s.** Every player, every tap: Ready, a vote, a seat. Measured at the
   owner's table (#268); the server's own share is about 50 ms, the rest is the trip. Idea: one trip instead of two (#270).
2. **An untimed talk stays open though everyone is ready.** All phones drop for longer than the grace period and come
   back; it waits until someone taps Ready off and on. Run. `register_connection` (`backend/apps/onuw/game_presence.py`)
   asks again whether the stage can end in the night and the vote, not the talk. Idea: ask in the talk too.
3. **An untimed stage waits for good for a phone that died right after the deal.** It read the game once (`GET /me/`) and
   never opened its socket, so it counts as here and nothing ever says it left. Run. `opened_by_reading`, same file.
   Idea: a read only puts the grace period off; the socket ends it.
4. **An older tap or message can win over a newer one.** A changed vote goes back when the first request arrives late
   (#16); a count or a "left the table" that lands late stays on the screen until the next one, as presence, progress and
   marks carry no order number. Read. Idea: number them, as the lobby's `rev` does.
5. **The table waits up to 40 s longer than its grace period for a phone that was there at the deal and never opens the
   game.** Run (round 2). The 40 s were for a phone that needed 38 s to see its line was dead; it now needs 13. Idea: a
   number of its own for the deal, about 20 s. The 40 s for a phone that drops in the game stay: they cover a late write.
6. **A phone that missed a message shows the old stage for 5 to 20 s.** The beat's work reads the table's number every 15 s
   and the next frame, 5 s later, carries it (`heartbeat_loop`, `backend/apps/core/presence.py`). Read. Idea: send a
   frame as soon as the work finds a new number. Built and taken out: it can overtake the event it tells of, which
   today's app never expects, and costs a needless read.
7. **A deal is the heaviest tap: 31 queries,** 14 of them while the table is locked. Measured
   (`backend/tests/perf/tap_budget.json`). Idea: see which can be one statement.
8. **An untimed talk waits for a phone that left, if the server stopped at that moment.** `ensure_timers`
   (`backend/apps/onuw/recovery.py`) plans a lost grace timer again in the night and the vote only, and the sweep needs its
   stored row. It ends when someone taps Ready again or the host moves on. Read; rare. Idea: fix it with number 2.
9. **A phone opening its line while Redis does not answer waits up to 8 s.** `group_add` in
   `backend/apps/core/consumers.py` and `backend/apps/onuw/consumers.py`: round 5 bounded the send and the leave only.
   Read; rare. Idea: the same `Patience`, once it is known what the phone does with a
   refused socket.
10. **Leaving can fail, or leave a table whose owner is not at it.** `LobbyLeaveView` (`backend/apps/core/views.py`) decides
    who is the owner and who is a member before it locks the table: a guest leaving as the last other person closes it
    gets a 500, and one made the owner at that moment could leave. Read; rare. Idea: lock first, then look.
11. **Two servers can disagree for a moment about who is gone.** The grace period is measured on the instance's clock, not
    the database's (`register_connection`, `opened_by_reading`). Read; small.
12. **A server that is stopping has little time to tidy up after many connected phones.** What is left is noticed after
    40 s. Read.

Not a fault a player sees: the night2 model (`docs/dev/models/night2`) starts with every phone connected, so it has no
player who never opens the game. `docs/dev/models/README.md` asks for a model change when a presence path changes.
