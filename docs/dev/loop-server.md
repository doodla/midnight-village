# The server's improvement loop

Each round, a fresh agent makes one improvement to `backend/`, proves it with a test that failed
before, and writes its line here.

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A quiet connection stays open; every ending tidies up | Ended by an error after 5.0 s, its places left behind | Stays open; all gone however it ends | Two libraries each had a 5 s default. Channels calls `disconnect` only for a phone that leaves. |
| 2 | A player dealt in who never opens the game counts as gone after the grace period | An untimed vote never ended | Ends 2.0 to 2.1 s after the deal (grace 2 s) | "Away" was only a phone seen leaving. The tools' players read and open no socket, so reading counts as opening. A line quiet at the deal gets 40 s more. |
| 3 | A finished grace timer, or an unchanged count, is not repeated | A `/me/` read: 16 to 17 queries and a timer | 7 to 8, no timer | A repair must be able to tell done from lost. |
| 4 | A tap that worked is answered as done even when its message cannot be sent | 500, and "Not sent." on the phone | 200 or 201; phones catch up by the beat | Only the after-commit effects may send to a group (a test holds it). An exception noted in a tool is a fault nobody has listed. |
| 5 | A Redis that connects and never answers costs one bounded wait | A deal 32.1 s; the app gives up at 10 s | 7.1 s; at most 8 s of waiting from one request | One limit served two jobs: silence is normal for a listener, a fault for a send. Limit what one request waits in all, and measure the table that sends the most. |
| 6 | A phone notices a dead line sooner: a frame every 5 s, the database work still every 15 | Noticed after 37.0 s | 12.0 s | One rhythm served two jobs. Two of the app's limits follow the pace: a line is reopened after more than 6 s of quiet, and an opening tried again after 12.5 s. |
| 7 | A server told to stop ends, with sockets open | Since round 1, with 8 sockets open, it never ended (still running at 20 s) | 0.7 to 0.9 s, 1.6 to 1.8 s with a silent Redis; a tap still being answered then can hold it for 8 s at most | A wait on an event loop that has ended never returns. No test had stopped a real server with sockets open. |
| 8 | A stage without a clock stops waiting for a phone that is not there | A phone that read once and died, a table that slept through its talk, a grace timer lost in the talk: each waited for good | Goes on 80 s after the last read, 25 s after the first ready phone is back, 25 to 40 s after the drop (grace 25 s) | "Here" needs an end as "gone" does: a sign of life counts for a while, not for good. One list of stages, not one per function. |
| 9 | A vote given back counts as the newest tap | A, moved to B (held up on its way), back to A: the late B won and was counted | The late B is refused (409); A stands | A tap that changes nothing is still a tap: compare and note before returning early. |
| 10 | "Try again" after a slow sign-in or table makes no second one, and a failed deep check asks once more | An answer after 25 s: 2 guests, 2 tables. One slow answer turned the live check red, without a cause | 1 guest, 1 table; red only when two asks fail, with a word for the cause | A phone waits as long as its library says, not as its setting says: 20 s in a browser where the code says 10. Measure it. |

## Candidates, worst first

What most often goes wrong or is slow for players, on the server's side. "Measured" and "run" were seen
happen; "read" is from the code only. Ranked again after round 6; round 8 took out three.

1. **A tap that asks the server takes about 0.7 s.** Every player, every tap: Ready, a vote, a seat. Measured at the
   owner's table (#268); the server's own share is about 50 ms, the rest is the trip. Idea: one trip instead of two (#270).
2. **An older message can win over a newer one.** A count or a "left the table" that lands late stays on the screen
   until the next one, as presence, progress and marks carry no order number. Read. Idea: number them, as the lobby's
   `rev` does.
3. **The table waits up to 40 s longer than its grace period for a phone that was there at the deal and never opens the
   game.** Run (round 2). The 40 s were for a phone that needed 38 s to see its line was dead; it now needs 13. Idea: a
   number of its own for the deal, about 20 s. The 40 s for a phone that drops in the game stay: they cover a late write.
4. **A phone that missed a message shows the old stage for 5 to 20 s.** The beat's work reads the table's number every 15 s
   and the next frame, 5 s later, carries it (`heartbeat_loop`, `backend/apps/core/presence.py`). Read. Idea: send a
   frame as soon as the work finds a new number. Built and taken out: it can overtake the event it tells of, which
   today's app never expects, and costs a needless read.
5. **A deal is the heaviest tap: 31 queries,** 14 of them while the table is locked. Measured
   (`backend/tests/perf/tap_budget.json`). Idea: see which can be one statement.
6. **A phone opening its line while Redis does not answer waits up to 8 s.** `group_add` in
   `backend/apps/core/consumers.py` and `backend/apps/onuw/consumers.py`: round 5 bounded the send and the leave only.
   Read; rare. Idea: the same `Patience`, once it is known what the phone does with a
   refused socket.
7. **Leaving can fail, or leave a table whose owner is not at it.** `LobbyLeaveView` (`backend/apps/core/views.py`) decides
   who is the owner and who is a member before it locks the table: a guest leaving as the last other person closes it
   gets a 500, and one made the owner at that moment could leave. Read; rare. Idea: lock first, then look.
8. **Two servers can disagree for a moment about who is gone.** The grace period is measured on the instance's clock, not
   the database's (`register_connection`, `opened_by_reading`). Read; small.
9. **A server that is stopping has little time to tidy up after many connected phones.** What is left is noticed after
   40 s. Read.
10. **A phone with no socket may still be told gone later for some cards than for others:** when window 1 is longer than
   about 40 s, or by a read some cards make only after a failed or late request. Read; rare.
11. **A tap without `asked` that arrives late still counts:** a first "leave" after its player sat down again takes them off
   the table; the same for sitting down, the "Play again" mark and Start. Run (round 9); rare. Idea: `asked` on them
   too; it needs a place to keep it (a migration) and the app. The host's "Play again" names no game either: a copy held
   up for a whole game would reopen the table over the next end board. Read. Idea: name the game.
12. **A second, different choose is answered 200 like the first, without saying it was not taken.** A page reloaded in the
   middle of a turn may then show the wrong picks as chosen. The answer does carry the player's own result, which names
   what was taken, but not as picks. Read. Idea: the 200 names the picks the server holds, to that player only.
13. **"Try again" still makes a second guest or table in four cases.** The server refuses after 18.5 s, as a browser waits
    20 s (`backend/apps/core/too_late.py`). Run: Android, which gives up at 10 s, when the server took 12; a commit held
    for 25 s. Read: an answer lost on its way back; time before Django runs, which no clock counts (a slow upload, a
    server process still starting). Idea: the app sends an id with the tap, the same on "Try again", and the server
    answers with what the first one made: one rule with `asked` (the contract, section 9), not a second one.
