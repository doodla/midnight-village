# The village front: an experiment

A friend scans the table's code and is at the table at once: a plain page
(`frontend/web/village_front.html`, no Flutter) draws 02, takes a seat already named after its
mark, and shows who is there, live. The app loads underneath and takes the seat over. Not in
the app: `index.html` does not hold it; `serve.py` lays it in.

- Try it: `just heavy bash tool/village_front/build.sh` once, then `tool/village_front/up.sh`
  (`--net table` for a slowed line). Open `http://127.0.0.1:18860`, make a table, and open its
  link in another browser profile. `?today` after the link shows the app as it is.
- `bench.py`: both ways from the scan to the table, in numbers. `film.py <folder>`: one scan,
  the friend's phone beside the host's.
- The server's half: `backend/apps/core/sit.py` (a seat with no name asked, and which of the
  table and the app loads first, learned from the phones' own reports).
- The app's half: `frontend/lib/core/web/village_front_web.dart` and the two promises in
  `frontend/web/flutter_bootstrap.js`.
