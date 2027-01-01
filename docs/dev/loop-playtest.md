# The playtest loop

Whole games on a local server, every player a real browser (`tool/playtest/`): `serve.sh` keeps a server and both
builds up, `run.sh <evening>` plays one of `evenings.py`. The end is checked against `reckon.py`, the rules worked
out apart from the server's engine.

- A fault is seen, repeated (how many of how many) and told apart from one of the bench. A leak is never described
  here before it is fixed.
- Pictures come seconds late on a busy machine: judge by the picture (`glass.py`), not by the words.
- How the line is cut decides the numbers: `line.py`.
- Chromium only. No real phone has been played.

Rounds 1 to 65, one line each: `git show 7f882369b:docs/dev/loop-playtest.md`.
