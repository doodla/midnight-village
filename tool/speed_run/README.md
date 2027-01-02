# The speed run

`/speed` on the live app plays a recorded game on the real screens and measures the pictures
(`frontend/lib/features/speed/`). Open it in Chrome on a phone, press Start, put the phone
down. `?renderer=js` runs the JavaScript build for that visit. It asks no server for anything
and leaves the phone's own storage alone. A run is the first four moments (deal to dawn)
twice, then the rest of the game twice, each from the table as on a new phone. What the
copied numbers mean: `SpeedResult.toJson` in `speed_result.dart`.

`/speed?trial=1` tries two changes before players get them: the small picture that makes the
effects ready before the table stands, and stepped board shadows. One Start plays four short
games (deal to dawn) as today and with the changes in turn, loads the page again before each,
and gives one result to copy. What it means: `SpeedTrial` in `speed_trial.dart`. It keeps two
keys: `speed-trial` in the tab, until the result is copied or the tab closed, and
`speed-trial-first` on the phone, the kind the last trial began with.

- `just speed-record` (`record.py`) remakes `frontend/assets/speed_run/ten.json`: one
  phone's answers and socket messages, step by step, from a game of ten on a local server.
  Remake it when `frontend/test/features/speed/` says a body no longer has the server's shape.
- `just speed-lab` (`lab.sh`, `lab.py`) runs it here and prints the JSON. There is no
  graphics chip here: it shows that the run works, not how fast a phone is. `--ratio 0.5`
  draws fewer pixels, for a run to set beside another; `--screen 320x568` is the smallest
  phone.
