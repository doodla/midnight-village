# Chrome on a phone: the bench and the baseline

How the app runs in Chrome on an Android phone, measured. Baseline: main at `2e4b4b7`, 24 Dec 2026, the
WebAssembly build players get. The work on it: `docs/dev/loop-perf.md`.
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
- **Opening the app**: `tool/chrome_bench/start.py --app <origin> --cpu 4 --runs 5`
  (first visits and repeat visits, the files and bytes fetched; `--trace` says what the open was spent on).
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
First traced run of the wasm build (4x, 4 Dec 2026): the game reaches "Play again -> 02". At rest a frame costs the
main thread 22 to 54 ms and the drawing thread 160 to 316 ms, nine tenths of it blocked on the graphics process
(the lab's software drawing, so not a phone's number).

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

At 4x, a first visit on the slowed network (150 ms, 9 Mbit/s), three runs of the bench (two of them traced):
the join screen is complete after 10.0, 10.7 and 13.0 s, screen 01 after 10.3, 11.8 and 12.5 s. The worst single frame is
0.6 to 1.6 s. In the traced runs the first 8 s are the download (main thread one third busy, much of it the page's own
waiting frames); the app then starts, and builds and draws its first screen, in about 2 s of work, in blocks of
85 to 475 ms, so the first picture is there about 10 s after the start. Making pictures ready (`createImageBitmap`) is
0.5 to 0.6 s of the whole moment. The WebAssembly itself compiles in 0.2 to 0.3 s on this thread.

**A player's download is shorter than the bench's (arithmetic, not a run).** The bench's file server sends files as they
are; the live app sends them compressed (brotli, read from it on 24 Dec): `main.dart.wasm` 1.27 MB instead of 3.34,
`skwasm.wasm` 1.57 MB instead of 3.61. At 9 Mbit/s that is 3.7 s less for these two, so about 4 to 5 s of download, not 8,
and the first screen about 6 to 9 s after the start. The bench's build also lacks the app's own service worker
(`tool/phone_frames/run.sh` does not run `node web_worker/fill.cjs`, the live build does): what the worker
fetches after a first visit's start, and all it saves a repeat one, are in no number here.

**An opening's length, before and after 24 Dec.** Until then the wait for a gap never came on these two screens (their
caret asks for a frame every 0.5 s), so each opening was 28 to 30 s long, about 18 s of it a screen at rest. The times on this page
that say when a screen is there (`content_ms`) and the worst frames mean the same before and after; an opening's length,
its frames and its share of frames over 16 ms do not compare across that day. The first run with the new end
(24 Dec, untraced): the join screen 11.3 s, screen 01 10.2 s, each as long as its `content_ms`.

Repeat visits of this build: not measured yet. (The JavaScript build, 3 Dec, on the live app at 4x: 6.0 s to the first picture on a first
visit, 3.4 s on a repeat one, all of it processor.)

## In a game

One untraced run and two traced ones, one game each, at 4x; the untraced and one traced run stopped at the
night pick, so what comes after it rests on one traced run (a trace slows the phone).

- **Every screen rests.** 0 frames in 3 s on the table, set-up and end board; 2 to 6 on 01, join, card,
  night, talk and vote (the clock's second, the sky). A resting clock screen costs the main thread 25 to 40 ms a second.
- **The main thread does not wait on graphics in a game**: the drawing thread does (nine tenths of its time, the lab's software drawing).
- **What a step costs the main thread** (traced, ms of work; paint = issuing the drawing, torn = torn paper's share of it),
  measured before a torn piece at rest was kept as one drawing ("Ranked causes", 1).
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
  traced (openings aside); the longest are Start a table (195, 218 and 383 ms), set-up's add a role (200, 267 and 329) and
  Edit to set-up (226, 285 and 299). A fourth run, untraced, a whole game later that day: 57 to 278 ms, and one of 549 ms (Edit to set-up).
- **A touch to the first change on screen**: 0.3 to 0.75 s on most taps at 4x. Part is the lab's drawing: not a phone's number.
- **Memory**: the script heap peaks at 50 MB in one game; skwasm's own memory and several games in a row are not measured yet.

## Ranked causes

1. **The deal's paint**: 1.3 of its 3.2 s, half of it torn paper sent again, call by call, on every frame. Since then a torn
   piece that holds still is kept as one drawing (`TornPaper`): the app's frame work in the deal went from
   2419 ms (2184 to 2565) to 1052 ms (976 to 1185), 3 runs a side, 4x. The drawing thread's work and the time to a tap's first change did not move.
2. **Opening**: on a first visit about 8 s of download in the bench (about 4 to 5 s for a player, by arithmetic: "Opening
   the app"), then about 2 s of processor work at 4x until the first screen is there.
3. **A tap builds and draws its whole screen again**: set-up 0.7 to 0.9 s a tap, its worst frame 150 to 330 ms.
4. **Screen changes**: 1.0 to 1.7 s of work each, spread over build, layout, paint and picture decoding.
5. **Text is measured again** on each rebuild: 75 to 200 ms of most steps (163 of the 922 on set-up).

Of the causes ranked on 3 Dec (the JavaScript build), the clock no longer redraws its screen and the main thread
no longer waits on graphics; a torn piece's edge is cut once, and the piece is sent call by call only while it moves or changes.
