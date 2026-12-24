# The server's improvement loop

Each round, a fresh agent makes one improvement to `backend/`, proves it with a test that failed
before, and writes its line here. Trial: 5 rounds.

| Round | Change | Before | After | Learned |
|---|---|---|---|---|
| 1 | A quiet connection stays open, and every ending of a connection is tidied up | With nothing to hear, a connection ended by an error after 5.0 s. One that ended by an error or was cancelled left its group places, heartbeat and presence row behind | Still open after 22 s, when the measurement stopped, and hears the next message. All three are gone however it ends; a second socket of the same player is untouched | Two libraries each had a 5 s default, and nothing kept them in order. Channels calls `disconnect` only for a phone that leaves. |

## Candidates

Real faults found and not taken. None is reproduced yet.

- A player dealt in whose phone was already away in the lobby, and who never opens the game, is never
  counted as gone, so each stage waits for them to its deadline
  (`backend/apps/onuw/readiness.py:119`, `_snapshot_player_roles` in
  `backend/apps/onuw/view_helpers.py`). Quite sure, from reading. Idea, no migration: at the deal,
  stamp the players whose lobby phone is away and start their grace period.
- The deal's message, and those of a lobby change, join and leave, are sent directly after the commit
  and not through `effects.send_after_commit`: a send that fails answers 500 for something that
  happened (`GameStartView.post` in `backend/apps/onuw/views.py`; `backend/apps/core/views.py`).
  Quite sure, from reading.
- The grace period is measured on the instance's clock, not the database's
  (`backend/apps/onuw/game_presence.py:163`). Sure, small.
