# Models of ordering and concurrency

Logic whose bugs live in the order of events (the server's stage handling, the phone's
outbox and fetch loop) is checked with small TLA+ models, one slice at a time: a model checker
walks every interleaving of requests, answers, lost messages, timers and restarts inside a
small bound, where tests check only the paths someone thought of.

## When

- A change to how the server orders, locks, retries or closes a stage (`backend/apps/onuw/choose_night.py`,
  `protocol.py`, `services` timer and presence paths, `backend/apps/core/timers.py`).
- A change to how the phone sends taps or re-reads state (`Outbox`, `LiveGameNotifier`,
  `frontend/lib/core/healing`).
- A review finds an ordering bug: model the slice to find its siblings before fixing it.

## How

1. Write the model from the code, not from the spec: one module per slice, its header
   naming the files and commit it was modelled from. Every `await` or transaction boundary
   is a point where any other step may happen.
2. Check it with TLC (`tla2tools.jar`, not in the repository; the run scripts read
   `$TLA2TOOLS`; `just models` runs them all).
3. Keep the bound small (two faults, one restart, two or three taps) and add a `FIX_*`
   constant per proposed fix, so the same model shows the bug and the fix.
4. Every finding becomes a real test that replays the path against the real code (backend:
   a pytest; phone: a widget/notifier test from recorded samples). The model is the search;
   the test is the guard.
5. Keep the model here with a README: what it models, what it leaves out, what it found and
   the commit that fixed it.
6. A rule the code breaks today and that nobody is fixing yet is a KNOWN gap: its run is a
   `known_<name>.cfg` that the run script expects to break (so a clean run means nothing
   changed), and the README gives its shortest trace in plain words.

## Models

| Folder | Slice |
|---|---|
| `night2/` | the server: a whole game, three phones |
| `docs/dev/models/phone/night`, `docs/dev/models/phone/day` | one phone: the night board, and the talk to the next game |
| `docs/dev/models/phone/seat` | one phone between tables and games: where it sits |
| `docs/dev/models/phone/lobby` | the host's phone in the lobby: the settings lane and the deal |
