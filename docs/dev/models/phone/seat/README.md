# Where the phone sits: a TLA+ slice (`PhoneSeat.tla`)

One guest phone from 02 through a game, play again and the next deal: everything that moves the
screen between tables and games (the list, the code it was read from and each `FIX_*` constant:
the module's header). The slow poll is left out: every heal must come from the phone's own reads.

Left out: the stages inside a game (the day model's), the lobby asking once per change of
status (the model asks on every such read), the host's taps, a cold open from `LastSeat`
(pinned by `app_open_test.dart`), a second table, joining again after leaving.

Rules: `NeverBack` (the screen never goes back to an older table than one it showed) and
`Converges` (the screen ends where the server is).

Bounds: two games; at most two socket drops, two resumes, one failed lobby read and one leave
(every finding needs at most one of each).

## Runs (`TLA2TOOLS=/path/to/tla2tools.jar ./runseat.sh`)

`seat` (the phone today), `seat_before` (before `ask-less`), `seat_beat`, `seat_token` and `seat_told`
(what an opening missed comes on it: `lobby_start_while_reading_test.dart`) hold. The others break, as recorded:

| Run | Constants | Breaks | Finding (test) |
|---|---|---|---|
| `seat_drop` | `FIX_ASKLESS`, `SEED_OVER_READ` | `Converges` | a seat put from `/me/` dropped a read that knew of play again (`live_game_test.dart`) |
| `zombie` | `ZOMBIE` without `FIX_BEAT` | `Converges` | a socket dead but open loses `game_started` (`socket_beat_test.dart`) |
| `lost` | `LOSE` without `FIX_TOKEN` | `Converges` | an event lost on a live socket (`resume_and_beat_test.dart`, `live_game_told_test.dart`) |
| `late` | without `FIX_LATE` | `NeverBack` | a late `game_started` put the phone back in a game it was past |
| `stale` | without `DROP_STALE` | `NeverBack` | why a seat from an event must drop a read already out |
| `noup` | without `FIX_UP` | `Converges` | an event said before a new screen's socket listened was missed |
| `leave` | without `FIX_403` | `Converges` | a seat built from a stale player list stranded a phone that had left (`where_asked_test.dart`) |
| `today` | `e48d802`, no fix | `Converges` | a deal missed while the socket was down healed only on the poll (`table_moves_on_test.dart`) |

Cost, accepted: a game screen's socket opening reads `/me/` once more on every phone at every
new game, since the first `/me/` goes out before the socket listens.
