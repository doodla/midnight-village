# The phone: TLA+ models of one phone

One phone against an abstract server that keeps `docs/specs/onuw/api-contract-v2.md`
("9. Sending a request twice"). Older names in the models: "protocol 2" is the only flow,
`ProtocolTwoGameNotifier` is `LiveGameNotifier`, sample names ending `_v2` are plain names.
Each finding is replayed against the real code by a test added with its fix. The scripts find
TLC at `$TLA2TOOLS` and fail when a run ends otherwise than recorded (TLC logs are not kept).

| Folder | Slice |
|---|---|
| `night/` (`PhoneNight.tla`, `runall.sh`, `rerun.sh`) | the look stage, window 1 (the Doppelganger's look and follow-up), window 2, the talk |
| `day/` (`PhoneDay.tla`, `runday.sh`) | the talk to the next game: the ready and vote lanes, `/me/`, `/me/table/`, the results, play again |
| `seat/` | where the phone sits between tables and games (its README) |
| `lobby/` | the host's settings lane in the lobby (its README) |

Rules. Night: `StoredAsIntended`, `OnePerTurn`, `NoChosenForUnusedTurn`, `FollowUpArmed`,
`ChosenNotForever`, `Converges`. Day: `TapOrder` (a lane's taps are stored in tap order),
`ScreenConverges`, `OutcomeLoads`, `GivenVoteEnds` and `ReadyEnds` (no clock: the game still goes on).

## What the runs found (fixed in `303f1df` unless named)

| Run | Broke | Finding |
|---|---|---|
| `chart`, `chart_robber` | `FollowUpArmed` | F1: a failed `/me/` after the first load was never fetched again |
| `v_minion` | `NoChosenForUnusedTurn` | F2: the turn was read from the prompt's `kind` |
| `v_oldserver` | `StoredAsIntended` | F4: without `chosen` a resent look is stored as the follow-up (server: `fb229fb`) |
| `day_outcome` | `OutcomeLoads` | F5: a failed `GET results/` was never fetched again |
| `day_screen` | `ScreenConverges` | F6: a lost play-again or deal event left the phone on the results |
| `day_zombie` | `ScreenConverges` | a socket that dies open strands the screen; fixed by the server's `beat` (`day_beat` holds) |
| `day_lost` | `ScreenConverges` | a frame lost on a live socket strands it; fixed by the table's token on the beat (`day_token` holds) |
| `day_late` | `TapOrder` | a late first tap stored over a newer one; fixed by `asked` (#16, `FIX_ASKED`: `day_asked` holds, `day_resend_order` with every tap sent again) |
| `day_held` | `GivenVoteEnds` | a table with no clock: a lost vote holds it for good; fixed by sending it again (`RESEND`: `day_resend` holds, the talk's Ready too, for one Ready, one pick and the vote given, up to the results) |
| `day_moved` | `TapOrder` | the server as it was: a vote given back to the stored name kept the older tap time, so the move before it could still land late. It notes it now (`FIX_NOTE`: `day_moved_noted`), which holds |

With the fixes `v_villager`, `v_actor`, `v_sleeper`, `v_robber_fix`, `v_minion_fix`,
`day_fix`, `day_askless` and `day_askless_order` (`FIX_ASKLESS`: the phone told its own view as
a stage opens), `day_told` (`FIX_TOLD`: as its socket opens), and `v_*_now` (`ANSWER_CARRIES`:
a choose's answer carries its results) hold.
