# Release scripts (work in progress, never merged)

Helpers around `just release`, which stays the only way to merge.

- `q.sh`: what runs and waits on GitHub.
- `state.sh <sha>`: every check not green; `[]` is green.
- `waitgreen.sh <sha>`: waits up to 30 minutes; ends with an error on red.
- `mergewhen.sh <numbers>`: waits for the running release to end, then merges. Set `TRAIN` to a clean checkout.
- `groupmerge.sh <joined tip> <numbers>`: both of the above in turn.
- `waitlive.sh <main sha>`: waits for the release and says how it ended.
- `chain_try.py <sha...>`: joins heads on main here and runs the commit gate.
  Run it with Python 3.14 from the root of this branch, whose `tool/joined_try.py` it needs.
