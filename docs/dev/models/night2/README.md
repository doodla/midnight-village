# Night2: a TLA+ model of one game on the server

A game from the deal (look stage) to the results, written from the code before the
`chosen` echo (its night2 is now `backend/apps/onuw/choose_night.py`).
Three phones: `d` the Doppelganger, `r` the Robber (also the host), `v` a Villager who can drop.

## What it models

- Every request handler is one atomic step under the Game row lock; `require_stage` refuses
  any token but the current one, so only requests for the current stage are steps.
- Timer `schedule` and `cancel` run after commit: pending batches applied by a later step, in
  any order (`MaxPending == 2`).
- `timers.fire` locks the row, checks its token, deletes it and runs the job, so late,
  duplicate and stale deliveries are no-ops.
- `GET /me/` reads the Game unlocked, then `ensure_timers` schedules from that snapshot: two steps.
- `v` drops, its grace runs out (`Tick`) and it comes back; the clock is abstracted: window 2's timer may
  fire at any time, so the table's extra night time (a later firing) adds no step, and a table whose host moves
  the game on (`host_moves_on`: no stage's timer fires) only takes steps away. `NobodyWaitsForGood` never counts on one.
- `v` may be dealt in without opening the game (`STARTS`), and may read it with no socket (`Read`).
- The server may stop once between a commit and its timers (`Lose`), and another phone's read or beat plans the
  grace timer of a stage that should have ended (`Repair`).
- The Doppelganger may resend her look once as if its answer was lost, then send her follow-up.
- A given vote (or one for no one) may move until the reveal.

Left out: other roles, a Ready taken back (`backend/tests/onuw/test_look_stage.py`), the picks' meaning, a `pick` (it moves no stage: `backend/tests/onuw/test_pick_races.py`),
the open "Who's with you?" (it only puts the early end off, to the window's end the model has:
`backend/tests/onuw/test_asks_hold.py`), card movements
and the win; resends of anything but
her look (`backend/tests/onuw/test_resend.py` covers every request sent twice); the queue
backend's retries, the sweep, host handover, play again, more than one dropped phone (so not a whole
table that comes back: `backend/tests/onuw/test_a_stage_without_a_clock.py`, `test_first_one_back.py`); the note that a drop is
dealt with (`backend/tests/onuw/test_grace_told_once.py`).

Rules: `ChooseLimit`, `AppliedAtMostOnce`, `AppliedExactlyOnce`, `LockedVoteKept`,
`FollowUpFromFollowUpRequest`, `FollowUpNotRefused`, and the temporal `PhaseForward`,
`VotesFinalAtReveal` and `ReachesResults` (not verified: TLC failed writing its state queue).

## Files and runs

| File | What it is |
|---|---|
| `Night2.tla` | The model; its header says what each part was modelled from. |
| `Night2.cfg` | Every rule, `VIEW NormView` (timer rows and ops of a passed stage count as equal). |
| `rest.cfg` | The same without the two bug rules. |
| `gone.cfg` | A phone that is not there: the server may stop once, and `NobodyWaitsForGood` (1.5 million states, about 1 min, no error; its bound is `Short`). With `FIX_GONE = FALSE` it breaks in 5 steps (a phone that read once and died) and, with `STARTS = {"on"}` too, in 13 (a grace timer lost in the talk). |
| `view.mjs` | Names for a chart of a run. |

```bash
java -cp tla2tools.jar tlc2.TLC -config Night2.cfg Night2.tla   # TLC is not in the repository
```

## What it found

A resent look was counted as the Doppelganger's second choose and read as her follow-up (she
robbed the player she had looked at; her real follow-up was refused). Fixed in `fb229fb`: every
`choose` carries `chosen`, and a lower count than the stored one is a resend answered alike
(`TestTheDoppelgangersResentLook` in `backend/tests/onuw/test_resend.py`; the other requests:
`docs/specs/onuw/api-contract-v2.md`, "9. Sending a request twice"). To check the fix in the
model, add `chosen` to `Choose` and re-run `Night2.cfg`.
