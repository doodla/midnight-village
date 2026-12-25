# Chrome on a phone: the bench and the baseline

How the app runs in Chrome on an Android phone, measured. Baseline: main at `2e4b4b7`, 24 Dec 2026, the
WebAssembly build players get. The work on it, dearest first: issue #542.
The speed spec is issue #268; the real phones' own numbers come from `just field-report` (the lead runs it).

## The bench

All of it is headless Chrome on this machine: a phone-sized screen (411 or 412 wide, 2.625 device
pixels), the processor slowed 1, 2, 4 or 6 times, the network slowed (150 ms added, 9 Mbit/s down, 3 up).

- **A whole game, every moment timed**: `just phone-frames --cpu 4 --games 1 --out f.json` (it existed).
  A tap's first change is the picture on the screen (Chrome's own frames of it), not the page's frame: in the build
  players get, the drawing thread's time is in it. A step is over once its last picture is on the screen.
  **An opening ends at its last change**: its last working frame or the last change of the picture, the later one
  (`tool/phone_frames/stillness.py`; two seconds of a blinking caret alone tell it, and are not counted; a file still
  coming, or a picture owed for longer than a caret's beat, starts the two seconds again).
  The JavaScript build draws a caret in the page's own frame, 230 to 390 ms at 4x: such frames are told by their half-second
  beat (checked on one saved run's two openings, not on a live one).
  A wait that ran out of time instead is said, with the pictures owed, and marked in the table ("the wait gave up").
  The run ends without a number when the phone ran another build than the one asked for (the app falls back to
  JavaScript by itself), or drew the WebAssembly one on the page's own thread though `PHONE_FRAMES_HEADERS` did not change
  the headers; the build that ran is printed and is `ran` in the JSON.
- **What each moment was spent on**: run it with `PHONE_FRAMES_FLAGS=--no-strip-wasm` (the build keeps its functions' names) and
  `--trace t.json`, then `tool/chrome_bench/causes.py f.raw.json t.json --wasm-symbols <build>/canvaskit/skwasm.js.symbols`.
  It ends with the ranking: every moment's main-thread ms by phase of a frame (build, layout, paint, torn edges, text
  layout, picture decoding), dearest first. Phases overlap (a LayoutBuilder builds inside layout): never add them up.
  Without names a phase is a dash.
  It reads Chrome's own trace (a trace Chrome cut short is said, and a moment past its end has no numbers): the page's main thread by kind of work and by part of the app, the
  functions by name, and the graphics process's time. For the JavaScript build give
  `--map <build>/main.dart.js.map` (made with `--source-maps`) and `--wasm-symbols <build>/canvaskit/chromium/canvaskit.js.symbols`.
  The raw file's `mem` has a traced run's memory once a second: ms, script heap, drawing library (CanvasKit's or skwasm's), in bytes.
  A traced run is slower: take names and shares from it, times from an untraced run.
- **The feel, worst moment first**: `just hill` plays whole games at five and at ten players, the same game every time, each
  friend's socket open as a phone's is, and gives each of eight moments its longest gap between pictures, touch to first
  change and share of pictures on time while something moves: median and range, in words and in a JSON file (hill.json).
  Which steps are in which moment, and what moving means: `tool/phone_frames/hill_score.py`. A longest gap is told apart
  into the page's own work, the drawing and waiting. A game whose page is not cross-origin isolated is no number.
  One more game a table counts the layers, strokes, clips and pictures of the heaviest frame, and the bytes of
  textures uploaded during a move (its times are not used; what shapes upload is not counted).
  `--moments "card,night pick"` ends each game after the last of them.
  `--tables eight` (only when named) has a moment more, "set-up": before its game the host taps five roles in and the same
  five out, ten taps 150 ms apart by the clock; also from each tap to the next picture, whatever that picture shows.
- **What the first time costs**: `just hill --twice` plays each game, Play again and the same game (same roles, seats and
  cards) on one page: each moment's first time beside its second, own work and longest stretch, the largest difference
  first. `--trace` adds a traced game: the pieces of code compiled inside each longest stretch, and their ms
  (`tool/phone_frames/hill_twice.py`; what else differs the second time is said under the table).
- **Two builds, which is better**: `just hill --sides <checkout A> <checkout B>` plays their games in turns and says of
  each moment whether B is better, worse or no different (`tool/phone_frames/hill_sides.py`: what decides, what is only
  told because this machine draws without a graphics chip). One checkout given twice shows the noise.
  For the script to play a branch with new gestures or words:
  a control keeps a semantics label, and its words come from the copy file by the key they had;
  a new gesture or a new screen gets its step in `script.py`, under a name `hill_score.MOMENTS` places (else it stops and says so);
  a screen that moves by itself comes to a stop, or the script waits for a still screen in vain.
- **A page with its own entry point, no server**: `just hill --scene <built web folder>` plays two scenes of one build in
  turns, the page's own work the judge; what the page must offer is in the head of `tool/phone_frames/hill_scene.py`.
  `--js` plays the build an iPhone runs: told, never judged.
- **Opening the app**: `just phone-frames --openings` (`tool/chrome_bench/openings.py`: first and repeat visits, cold and by a
  table's link, bytes, processor time, long tasks; `--trace <folder>`). An app already served, the live one too: `tool/chrome_bench/start.py`.
- **A change against main**: `PHONE_FRAMES_FRONTEND=<checkout>/frontend just phone-frames ...` measures another checkout the same way.
- **The words it looks for** are the measured app's own, by copy key (`tool/phone_frames/app_words.py`).
  A reworded control needs no bench edit; a key the app lacks stops the run before the build, with one line naming the key and its file.

### Other builds

Plain `just phone-frames` (and so `just speed-verdict` and `just play-through`) builds what players get: the WebAssembly
build, with the live build's flags (`frontend/tool/vercel_build.sh`) and served with its headers (`frontend/vercel.json`).
The settings are in `tool/phone_frames/build_kind.sh`:

- The JavaScript build alone, what a browser that cannot run the other gets: `PHONE_FRAMES_BUILD=js just phone-frames ...`
- One checkout, two builds, a verdict: `just speed-verdict HEAD HEAD --base-env PHONE_FRAMES_BUILD=js`
  (`--head-env` sets the other side; each side gets only its own settings).
  "Across moments": slower on 16 of 16 is a shift, not "level".
- `PHONE_FRAMES_FLAGS` adds build flags (split at spaces, no quotes);
  `PHONE_FRAMES_HEADERS="Name: value; Name: value"` replaces the headers (a value cannot hold `;`; empty sends none).

The build and its flags name its folder and are in its stamp; headers are not, since they do not change the build.

The wasm build draws on a thread of its own (the drawing thread). causes.py prints
`drawing thread busy N ms: ...` for each moment and its worst frame (JSON `worker_busy_ms`, `worker_kinds_ms`);
a build without one says "no drawing thread", and a moment the trace does not cover says "NOT IN THE TRACE".

### What the lab can and cannot say

The lab has no graphics chip: Chrome draws in software in its graphics process, and the page waits for it
on every frame. That wait is over half of every lab frame, so **a lab frame time is not a phone's frame time**,
and every lab frame is over 50 ms even with the processor not slowed.

- **Carries over to a phone**: the processor time on the page's main thread outside that wait (the app's
  code, Flutter, the drawing library CanvasKit, garbage collection), how many frames a screen draws, what
  is fetched at the start, memory.
- **Needs the owner's phone**: how long a frame waits on a real graphics chip, and so the share of frames
  over 50 ms. The lab's graphics time only says how much drawing was asked for.

## Opening the app

`just phone-frames --openings`, 24 Dec, main at `c160cb2e`: files compressed as the live host sends them, the app's own
service worker, 4x, the phone network (150 ms, 9 Mbit/s, in the file server), three runs, median (range), from `/`:

| visit | first screen, ms | of it to Flutter's first frame | main thread's work, ms | tasks over 50 ms together | the app's files, kB |
|---|---|---|---|---|---|
| first | 6070 (5903 to 6453) | 4442 | 2346 (2188 to 2577) | 872 | 34, 4079 |
| second (each file asked for again, "unchanged") | 2999 (2951 to 3340) | 1724 | 2067 (2026 to 2268) | 917 | 28, 8 |
| later (from the worker) | 2270 (2262 to 2328) | 1029 | 1557 (1503 to 1709) | 498 | 1, 0 |

The same runs two hours later, on a busier machine, were 10 to 60% slower: compare only runs taken in turns.

## In a game

One untraced run and two traced ones, one game each, at 4x; the untraced and one traced run stopped at the
night pick, so what comes after it rests on one traced run (a trace slows the phone).

- **Every screen rests.** 0 frames in 3 s on the table, set-up and end board; 2 to 6 on 01, join, card,
  night, talk and vote (the clock's second, the sky). A resting clock screen costs the main thread 25 to 40 ms a second.
- **What a step costs the main thread** (traced, ms of work), measured before a torn piece at rest was kept as one drawing (#487):

| step | all |
|---|---|
| Start the game, the deal, your card (265 frames) | 3243 |
| vote to end board | 1741 |
| night to talk | 1674 |
| Start a table | 1549 |
| talk to vote | 1322 |
| card to night | 1047 |
| set-up: add a role | 922 |
| set-up: take it out | 705 |
| hold the card | 641 |
| Play again | 639 |
| Edit to set-up | 600 |
| a friend joins (each) | 140 to 206 |
