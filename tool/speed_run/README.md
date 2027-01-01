# The speed run

`/speed` on the live app plays a recorded game on the real screens and measures the pictures
(`frontend/lib/features/speed/`): the deal, the card turn, nightfall and dawn, twice. Open
it in Chrome on a phone, press Start, put the phone down. `?renderer=js` runs the JavaScript
build for that visit. It asks no server for anything and leaves the phone's own storage
alone. Both rounds start as on a new phone. There is no score where the phone's animations
are off, or where a moment had no pictures; the copied result says which.

- `just speed-record` (`record.py`) remakes `frontend/assets/speed_run/ten.json`: one
  phone's answers and socket messages, step by step, from a game of ten on a local server.
  Remake it when `frontend/test/features/speed/` says a body no longer has the server's shape.
- `just speed-lab` (`lab.sh`, `lab.py`) runs it here and prints the JSON. There is no
  graphics chip here: it shows that the run works, not how fast a phone is. `--ratio 0.5`
  draws fewer pixels, for a run to set beside another.
