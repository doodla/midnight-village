# The server's improvement loop

Each round, a fresh agent makes one improvement to `backend/`, proves it with a test that failed
before, and writes its line here. Trial: 5 rounds.

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A quiet connection stays open, and every ending of a connection is tidied up | With nothing to hear, a connection ended by an error after 5.0 s. One that ended by an error or was cancelled left its group places, heartbeat and presence row behind | Still open after 22 s, when the measurement stopped, and hears the next message. All three are gone however it ends; a second socket of the same player is untouched | Two libraries each had a 5 s default, and nothing kept them in order. Channels calls `disconnect` only for a phone that leaves. |
| 3 | A finished grace timer is not repeated, nor a count that has not changed | With one player gone past the grace period, a `/me/` read in the look, the night or the vote made 16 to 17 queries and planned 1 timer; each firing made 12 to 14 more, most under the Game lock, and outside the night sent the same count | The read makes the 7 to 8 queries and the beat the 6 it makes with everyone here, with no timer and no message. The one firing makes 1 query more, to note it is done. A lost firing, or a count that could not be sent, is still repaired | "Nothing is pending" was read as "it was lost". A repair must be able to tell done from lost. |
| 4 | A tap that worked is answered as done, even when its message to the table cannot be sent | With every send failing, a deal, a settings change, a join and both kinds of leave happened and answered 500: the phone says "Not sent." and a second deal is refused. Each sent its last message by itself: 4 round trips to Redis, which the tap budget left out | The same five answer 200 or 201, and phones catch up at the next beat. 2 round trips each, counted. A test fails if anything but the after-commit effects sends to a group | The rule was written down, but five places predated it and only a comment in the cost tool said so. An exception noted in a tool is a fault nobody has listed. |

## Candidates

Real faults found and not taken. None is reproduced yet.

- A player dealt in whose phone was already away in the lobby, and who never opens the game, is never
  counted as gone, so each stage waits for them to its deadline
  (`backend/apps/onuw/readiness.py:119`, `_snapshot_player_roles` in
  `backend/apps/onuw/view_helpers.py`). Quite sure, from reading. Idea, no migration: at the deal,
  stamp the players whose lobby phone is away and start their grace period.
- A leave decides who is the owner and who is a member before it locks the table (`LobbyLeaveView` in
  `backend/apps/core/views.py`). A guest leaving as the last other person closes the table gets a
  500; one who is made the owner at that moment could leave a table whose owner is not at it. Quite
  sure, from reading; rare. Idea: lock first, then look.
- The grace period is measured on the instance's clock, not the database's
  (`register_connection` in `backend/apps/onuw/game_presence.py`). Sure, small.
- In the talk a grace timer whose stored row is gone (the process died between the commit and the
  scheduling) is not planned again: `ensure_timers` plans them in the night and the vote only, and the
  sweep needs the row. With no clock on the talk it then waits for a phone that left until someone taps
  "ready" again or the host moves on (`backend/apps/onuw/recovery.py`). Sure, from reading; rare.
