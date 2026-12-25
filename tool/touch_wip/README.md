# Work in progress: film and measuring scripts for touch

Parked as they were used, not reviewed, not wired to anything. Paths at the top of each file
point at the machine they ran on and must be changed.

- `*_film_test.dart`: copy into `frontend/test_screens/`; draws a moment frame by frame on a
  driven clock ("as designed": says nothing about speed on a phone).
- `late_finger_main.dart`, `slip_probe_test.dart`: probes for a finger that lands around a screen change.
- `card_live.js`, `rope_live.js`, `rope_flutter.js`: play a built page in Chromium with real touch events.
- `meter.js`: longest frame and touch answer times inside a page.
- `rope/`: the drawn rope, its springs in `numbers.md`.
