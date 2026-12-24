# Where the phone sits: a TLA+ slice (`PhoneSeat.tla`)

One guest phone from 02 through a game, play again and the next deal. It models what moves the
screen between tables and games: the events (`game_started`, `game_results`, `play_again`),
`/me/table/` reads (all through `askWhere`), the lobby's reads and the phone's own player list,
the game's `/me/` (refused to a non-player), leaving, sockets that open late, drop and come
back, sleep and resume. The slow poll is left out: every heal must come from the phone's own
reads. The table is a version: 0 waiting, 1 game 1, 2 its results, 3 waiting again, 4 game 2;
`NoTable` once the phone has left.

Left out: the stages inside a game (the day model's), the lobby asking once per change of
status (the model asks on every such read), the host's taps, a cold open from `LastSeat`
(pinned by `app_open_test.dart`), a second table, joining again after leaving.

Rules: `NeverBack` (the screen never goes back to an older table than one it showed) and
`Converges` (the screen ends where the server is).

Bounds: two games; at most two socket drops, two resumes, one failed lobby read and one leave
(every finding needs at most one of each). Reads are not numbered: a `/me/table/` read is the
newest asked for or not (`cur`), which is all the app decides on (Riverpod applies the newest
build's alone).

## Runs (`TLA2TOOLS=/path/to/tla2tools.jar ./runseat.sh`)

| Run | Constants | Ends | Finding (test) |
|---|---|---|---|
| `seat` | the phone today (`FIX_ASKLESS`) | holds | |
| `seat_before` | before `ask-less` | holds | |
| `seat_beat` | `ZOMBIE`, `FIX_BEAT` | holds | |
| `seat_token` | `ZOMBIE`, `LOSE`, `FIX_BEAT`, `FIX_TOKEN` | holds | |
| `seat_told` | `seat_token` with `FIX_TOLD` | holds | what a socket's opening missed comes on it, once or twice (`lobby_start_while_reading_test.dart`) |
| `seat_drop` | `FIX_ASKLESS`, `SEED_OVER_READ` | breaks `Converges` | a seat put from `/me/` dropped a read that knew of play again (`live_game_test.dart`) |
| `zombie` | `ZOMBIE` without `FIX_BEAT` | breaks `Converges` | a socket dead but open loses `game_started` (`socket_beat_test.dart`) |
| `lost` | `LOSE` without `FIX_TOKEN` | breaks `Converges` | an event lost on a live socket (`resume_and_beat_test.dart`, `live_game_told_test.dart`) |
| `late` | without `FIX_LATE` | breaks `NeverBack` | a late `game_started` put the phone back in a game it was past |
| `stale` | without `DROP_STALE` | breaks `NeverBack` | why a seat from an event must drop a read already out |
| `noup` | without `FIX_UP` | breaks `Converges` | an event said before a new screen's socket listened was missed |
| `leave` | without `FIX_403` | breaks `Converges` | a seat built from a stale player list stranded a phone that had left (`where_asked_test.dart`) |
| `today` | `e48d802`, no fix | breaks `Converges` | a deal missed while the socket was down healed only on the poll (`table_moves_on_test.dart`) |

Cost, accepted: a game screen's socket opening reads `/me/` once more on every phone at every
new game, since the first `/me/` goes out before the socket listens.
