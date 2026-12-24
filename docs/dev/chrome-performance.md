# Chrome on a phone: the bench and the baseline

How the app runs in Chrome on an Android phone, measured. Baseline: main at `2e4b4b7`, 24 Dec 2026, the
WebAssembly build players get. The work on it: `docs/dev/loop-perf.md`.
The speed spec is issue #268; the real phones' own numbers come from `just field-report` (the lead runs it).

## The bench

All of it is headless Chrome on this machine: a phone-sized screen (411 or 412 wide, 2.625 device
pixels), the processor slowed 1, 2, 4 or 6 times, the network slowed (150 ms added, 9 Mbit/s down, 3 up).

- **A whole game, every moment timed**: `just phone-frames --cpu 4 --games 1 --out f.json`.
  A tap's first change is the picture on the screen (Chrome's own frames of it), not the page's frame: in the build
  players get, the drawing thread's time is in it. A step is over once its last picture is on the screen.
  **An opening ends at its last change**: its last working frame or the last change of the picture, the later one
  (`tool/phone_frames/stillness.py`; two seconds of a blinking caret alone tell it, and are not counted).
  The JavaScript build's caret frames are told by their half-second beat (checked on one saved run).
  A wait that ran out of time instead is said, with the pictures owed, and marked in the table ("the wait gave up").
  The run ends without a number when the phone ran another build than the one asked for (the app falls back to
  JavaScript by itself), or drew the WebAssembly one on the page's own thread with the usual headers; the JSON's `ran` says which ran.
- **What a screen costs while a player only looks at it**: `just phone-frames --at-rest --out f.json`
  (`tool/phone_frames/at_rest.py`): one game, each screen then left alone for 30 s. Its output says
  what it cannot tell apart or does not watch. What a change adds: a run before it and one after.
- **What each moment was spent on**: run it with `PHONE_FRAMES_FLAGS=--no-strip-wasm` (the build keeps its functions' names) and
  `--trace t.json`, then `tool/chrome_bench/causes.py f.raw.json t.json --wasm-symbols <build>/canvaskit/skwasm.js.symbols`.
  It ends with every moment's main-thread ms by phase of a frame (build, layout, paint, torn edges, text
  layout, picture decoding), dearest first. Phases overlap (a LayoutBuilder builds inside layout): never add them up.
  Without names a phase is a dash.
  It reads Chrome's own trace (a trace Chrome cut short is said, and a moment past its end has no numbers): the page's main thread by kind of work and by part of the app, the
  functions by name, and the graphics process's time. For the JavaScript build give
  `--map <build>/main.dart.js.map` (made with `--source-maps`) and `--wasm-symbols <build>/canvaskit/chromium/canvaskit.js.symbols`.
  The raw file's `mem` has a traced run's memory once a second: ms, script heap, drawing library (CanvasKit's or skwasm's), in bytes.
  A traced run is slower: take names and shares from it, times from an untraced run.
- **Opening the app**: `just phone-frames --openings` (`tool/chrome_bench/openings.py`: first and repeat visits, cold and by a
  table's link, bytes, processor time, long tasks; `--trace <folder>`). An app already served, the live one too: `tool/chrome_bench/start.py`.
- **A change against main**: `PHONE_FRAMES_FRONTEND=<checkout>/frontend just phone-frames ...` measures another checkout the same way.
- **The words it looks for** are the measured app's own, by copy key (`tool/phone_frames/app_words.py`).
  A key the app lacks stops the run before the build, named.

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

A table's link is within 0.4 s of these. With no network wait (`--net none`) the three are 3.0, 2.7 and 2.5 s; not slowed
either (`--cpu 1`), 1.7, 1.6 and 1.4 s with 0.5, 0.5 and 0.4 s of work.
The launch mark goes before 01 is drawn: until then the screen is empty, 1.2 to 2.1 s from Flutter's first frame at 4x,
0.2 to 0.3 s at 1x. The drawing thread's first picture takes 0.9 to 1.1 s at both speeds (12 traced visits), mostly a wait
for the lab's software drawing, 0.16 to 0.22 s its own work: at 4x it falls in that empty time, at 1x before Flutter marks
its first frame. `--cpu` does not reach that thread. An estimate, not measured: a phone four times slower would need 0.6 to
0.9 s for that work, and its own graphics wait on top.
Not in these numbers: HTTP/2, setting up the connection, a slowed drawing thread.
The same runs two hours later, on a busier machine, were 10 to 60% slower: compare only runs taken in turns.

An opening's length, frames and share of frames over 16 ms do not compare with numbers from before 24 Dec (the bench
then waited 18 s more on a screen at rest); `content_ms` and the worst frames do.

## In a game

One untraced run and two traced ones, one game each, at 4x; the untraced and one traced run stopped at the
night pick, so what comes after it rests on one traced run (a trace slows the phone).

- **Every screen rests** (`--at-rest`, 24 Dec, main at `40df1e2a`, 4x, one run). Every frame came on a caret's half second
  (01) or a clock's second (04 to 09), one or two at a time. The network took 1.1 ms/s at most:

| 30 s on | frames | their work, ms/s | dearest, ms | unsorted, ms/s |
|---|---|---|---|---|
| 01 | 60 | 38 to 39 | 29 | 8 to 9 |
| 02, 03, end board | 0 | 0 | 0 | 0.3 to 3.4 |
| 04 | 38 | 26 | 41 | 3.5 |
| 06 | 35 | 27 | 42 | 5.4 |
| 08 | 40 | 31 | 50 | 4.9 |
| 09 | 36 | 27 | 46 | 3.7 |

- **The main thread does not wait on graphics in a game**: the drawing thread does (nine tenths of its time, the lab's software drawing).
- **What a step costs the main thread** (traced, ms of work; paint = issuing the drawing, torn = torn paper's share of it),
  measured before a torn piece at rest was kept as one drawing (round 1 of `docs/dev/loop-perf.md`).
  Build and layout overlap, since some of the screen is built inside layout:

| step | all | build | layout | paint | torn |
|---|---|---|---|---|---|
| Start the game, the deal, your card (265 frames) | 3243 | 262 | 247 | 1329 | 682 |
| vote to end board | 1741 | 372 | 382 | 286 | 73 |
| night to talk | 1674 | 247 | 210 | 315 | 53 |
| Start a table | 1549 | 293 | 257 | 159 | 128 |
| talk to vote | 1322 | 208 | 180 | 207 | 68 |
| card to night | 1047 | 116 | 107 | 213 | 52 |
| set-up: add a role | 922 | 345 | 288 | 346 | 296 |
| set-up: take it out | 705 | 294 | 249 | 231 | 192 |
| hold the card | 641 | 103 | 113 | 129 | 40 |
| Play again | 639 | 206 | 214 | 181 | 136 |
| Edit to set-up | 600 | 122 | 166 | 153 | 120 |
| a friend joins (each) | 140 to 206 | 47 to 77 | 44 to 85 | 44 to 50 | 38 to 44 |

- **Frames over 50 ms**: 1 to 7 in every step above. A step's worst frame is 56 to 285 ms untraced, 71 to 383 ms
  traced (openings aside); the longest are Start a table, set-up's add a role and Edit to set-up.
- **A touch to the first change on screen**: 0.3 to 0.75 s on most taps at 4x. Part is the lab's drawing: not a phone's number.
- **Memory**: the script heap peaks at 50 MB in one game; skwasm's own memory and several games in a row are not measured yet.

What to do about them, dearest first: `docs/dev/loop-perf.md`, "Candidates".
