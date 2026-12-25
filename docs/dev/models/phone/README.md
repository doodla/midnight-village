# The phone: TLA+ models of one phone

One phone against an abstract server that keeps `docs/specs/onuw/api-contract-v2.md`
("9. Sending a request twice"). "Protocol 2" in the models is today's only flow, `LiveGameNotifier`.
Each finding is replayed against the real code by a test added with its fix.

| Folder | Slice |
|---|---|
| `night/` (`PhoneNight.tla`, `runall.sh`, `rerun.sh`) | the look stage, window 1 (the Doppelganger's look and follow-up), window 2, the talk |
| `day/` (`PhoneDay.tla`, `runday.sh`) | the talk to the next game: the ready and vote lanes, `/me/`, `/me/table/`, the results, play again |

`seat/` and `lobby/` have their own README. Each `.tla` says what its constants (`FIX_*`: one fix,
on or off) and its rules (its "rules" section) mean. The scripts find TLC at `$TLA2TOOLS`. All but the
night's fail when a run ends otherwise than recorded; the night's only write down what broke, beside them.

## What the runs found

Day: `runday.sh` names each run that must break, and its finding; every other holds.
Night (the other `v_*` runs hold):

| Run | Broke | Finding |
|---|---|---|
| `chart`, `chart_robber` | `FollowUpArmed` | F1: a failed `/me/` after the first load was never fetched again |
| `v_minion` | `NoChosenForUnusedTurn` | F2: the turn was read from the prompt's `kind` |
| `v_oldserver` | `StoredAsIntended` | F4: without `chosen` a resent look is stored as the follow-up (server: `fb229fb`) |
