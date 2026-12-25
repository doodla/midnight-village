# A table of friends played by the computer (work in progress)

Plays whole evenings of the real app, on a local build and a local server only: one Chrome phone per
player, one shared conversation, one log. Not finished, not covered by tests, never on main as it is.

1. `export FRIENDS_DIR=<a folder outside the repo>`; everything is written there.
2. `just heavy bash tool/friends/build.sh <checkout> <name> <app port> <server port>`.
3. In the checkout: `HARNESS_PORT=<server port> HARNESS_DB_NAME=midnight_village_harness_<name> just harness-serve`.
4. `tool/phone_frames/app_server.py serve $FRIENDS_DIR/<name>/packed <app port> ""`.
5. `SET='{}' NAMES=Ann,Bo,Cy,Di tool/friends/open.sh <evening> <port> <app port> <server port> '{}' <plan or ''> <checkout>`.
6. `tool/friends/seat.sh $FRIENDS_DIR/<evening> <port> <name>` prints each player's own command (their P).
7. Give each player `seat-brief.md`, who they are and their P. They see only their own phone.

Reading an evening (run in `$FRIENDS_DIR`): `follow.py` (what was said, felt, the phases), `votes.py` and
`allvotes.py` (pick to button), `lastone.py` (who everybody waited for), `dawn.py` (touches round dawn),
`away.py` (phones put away), `morning.py` and `sheet.py` (pictures side by side).
By script, no players: `knock.cjs` (a tap round the opening of the vote; `HOLD=600` for a long finger),
`press2.cjs` with `presscount.py`, `tapcase.cjs` (taps round the night), `leave.cjs` (friends who go).

Traps: `scan` needs a Python with opencv (`QR_PYTHON`). A plan must deal exactly the table's deck. Seats
are shuffled each game. A computer player takes 2 to 10 seconds per tap: read the log before calling
anything a fault. Points on the screen (411 by 915) are written by hand and go stale with the layout.
