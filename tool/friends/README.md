# Friends played by the computer (work in progress)

Whole evenings on a local build and server only. `FRIENDS_DIR` is a folder outside the repo; each script's first line says how to call it.

1. `just heavy bash tool/friends/build.sh <checkout> <name> <app port> <server port>`
2. `HARNESS_PORT=<server port> just harness-serve`, and `app_server.py serve <packed> <app port> ""`
3. `open.sh`, then `seat.sh` per player; give each `seat-brief.txt`, who they are and their command.
4. Read it with `follow.py`, `votes.py`, `lastone.py`, `dawn.py`.

Count from the log, never from what a player says. Screen points go stale with the layout.
