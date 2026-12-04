# Chrome on a phone: the bench and the baseline

How the app runs in Chrome on an Android phone, measured. Baseline: main at `eb798d9`, 3 Dec 2026.
The speed spec is issue #268; the real phones' own numbers come from `just field-report` (the lead runs it).

## The bench

All of it is headless Chrome on this machine: a phone-sized screen (411 or 412 wide, 2.625 device
pixels), the processor slowed 1, 2, 4 or 6 times, the network slowed (150 ms added, 9 Mbit/s down, 3 up).

- **A whole game, every moment timed**: `just phone-frames --cpu 4 --games 1 --out f.json` (it existed).
- **What each moment was spent on**: add `--trace t.json`, then
  `tool/chrome_bench/causes.py f.raw.json t.json --wasm-symbols <build>/canvaskit/skwasm.js.symbols`
  (the JavaScript build: `--map <build>/main.dart.js.map --wasm-symbols <build>/canvaskit/chromium/canvaskit.js.symbols`;
  `--wasm-symbols` once per drawing library, each naming only its own).
  It reads Chrome's own trace (a trace Chrome cut short is said, and a moment past its end has no numbers): the page's main thread by kind of work and by part of the app, the
  functions by name, the drawing thread, and the graphics process's time. A JavaScript build has a map when made with `--source-maps`.
  The WebAssembly build's `main.dart.wasm` has no names and no map here: its time is one part
  (the app, Flutter and the engine together), and causes.py says so; so is a drawing library run without its symbols.
  A traced run is slower: take names and shares from it, times from an untraced run.
- **Opening the app**: `tool/chrome_bench/start.py --app <origin> --cpu 4 --runs 5`
  (first visits and repeat visits, the files and bytes fetched, which build each open ran; `--trace` says what the open was spent on).
- **A change against main**: `PHONE_FRAMES_FRONTEND=<checkout>/frontend just phone-frames ...` measures another checkout the same way.

### The builds

Plain `just phone-frames` builds and serves the default as deployed, read from the measured checkout's own
files and never copied: the flags of the `flutter build web` line of `frontend/tool/vercel_build.sh`
(today `--wasm --no-web-resources-cdn`) and each path's headers from `frontend/vercel.json` (today
cross-origin isolated). It says which build before building; a line or a path pattern it cannot read stops it with the reason.
The run then prints what the page opened as, from the files it fetched, e.g.
`opened as: main.dart.wasm, drawing with skwasm, cross-origin isolated`.

- **The JavaScript build with CanvasKit**, for comparison: `PHONE_FRAMES_FLAGS= PHONE_FRAMES_HEADERS= just phone-frames ...`
  (set empty: no flags, no headers; it prints `opened as: main.dart.js, drawing with CanvasKit, not cross-origin isolated`).
- **Other settings**: `PHONE_FRAMES_FLAGS` (split at spaces, no quotes) and
  `PHONE_FRAMES_HEADERS="Name: value; Name: value"` (a value cannot hold `;`; sent on every response)
  replace the deploy's flags or headers when set.
- **One checkout, two builds, a verdict**: `just speed-verdict HEAD HEAD --head-env PHONE_FRAMES_FLAGS= --head-env PHONE_FRAMES_HEADERS=`
  (the default against the JavaScript build; `--base-env` sets the other side; each side gets only its own settings).

The flags name the build's folder (`frontend/build/phone_frames_<hash>/`) and are in its stamp, so the two builds
are kept apart; headers are not, since they do not change the build.

The wasm build draws on a thread of its own (the drawing thread). The run's frame times are the page's
main thread only, and it says so; the drawing thread's time is in a trace. causes.py prints
`drawing thread busy N ms: ...` for each moment and its worst frame (JSON `worker_busy_ms`, `worker_kinds_ms`);
a build without one says "no drawing thread", and a moment the trace does not cover says "NOT IN THE TRACE".
First traced run of the wasm build (then a try-it link, now the default; 4x, 4 Dec 2026): the game reaches "Play again -> 02". At rest a frame costs the
main thread 22 to 54 ms and the drawing thread 160 to 316 ms, nine tenths of it blocked on the graphics process
(the lab's software drawing, so not a phone's number).

### What the lab can and cannot say

The lab has no graphics chip: Chrome draws in software in its graphics process, and the page waits for it
on every frame. That wait is over half of every lab frame, so **a lab frame time is not a phone's frame time**,
and every lab frame is over 50 ms even with the processor not slowed.

- **Carries over to a phone**: the processor time on the page's main thread outside that wait (the app's
  code, Flutter, the drawing library when it draws there, garbage collection), how many frames a screen draws, what
  is fetched at the start, memory. The default build's drawing library, skwasm, works on its own thread:
  its processor time outside the wait carries over too.
- **Needs the owner's phone**: how long a frame waits on a real graphics chip, and so the share of frames
  over 50 ms. The lab's graphics time only says how much drawing was asked for.

## Opening the app (the live app, 5 opens each: median, lowest to highest)

Time to Flutter's first picture, in seconds.

| processor | first visit | repeat visit |
|---|---|---|
| not slowed | 4.1 (4.1 to 4.2) | 1.1 (1.1 to 1.2) |
| 4x | 6.0 (5.7 to 7.7) | 3.4 (2.9 to 4.8) |
| 6x | 7.7 (7.4 to 9.0) | 5.0 (4.5 to 5.6) |

- The screen is all there about 1.3 to 3 s after the first picture (first visit at 4x: 8.7 s, 7.9 to 8.9).
- A first visit fetches 35 files, 3.9 MB over the wire (10.7 MB unpacked): the drawing library
  `canvaskit.wasm` 1.6 MB (from `www.gstatic.com`, a second host), the app's code `main.dart.js` 1.1 MB,
  the 13 role pictures and 3 scenes about 1.0 MB, five fonts 0.14 MB. With the processor not slowed the
  first visit is the download (4.1 s).
- A repeat visit fetches nothing over the network (28 files from the service worker, 4 from the cache).
  Its time is processor work. One traced repeat open at 4x (5.3 s under the trace): the drawing library
  1.2 s and its calls into the browser 0.9 s, the browser's own work 1.0 s, Flutter 0.9 s, Dart's library
  0.5 s, compiling 0.5 s, waiting on graphics 0.6 s.
- The renderer is CanvasKit (the build `flutter build web --release` makes: dart2js, the `chromium` variant).
  These numbers are that build, which the default no longer is; the default is WebAssembly on its own thread
  (`docs/dev/deploy-vercel.md`, "The app"), not yet measured here ("The builds" says how).

## In a game

Six untraced whole games (4x three times; 1x, 2x and 6x once) and three traced.

- **Which screens rest.** Table, set-up and the end board draw nothing at rest (0 frames in 3 s). The card,
  night, talk and vote screens do not: the countdown ticks once a second and each tick draws the whole
  screen 2 times (card, night) or 3 times (talk, vote). On the web any frame draws the whole screen again.
- **What one frame costs** (card screen at rest, 4x, three traced games). The reader gives two measures
  of the same frames, and prints both with what is left over. From the trace's tasks, which add up to the
  frame: busy 424, 457 and 472 ms a frame = blocked waiting on the graphics process 255, 270, 302 +
  processor 169, 187, 170 (of the processor, 31 to 37 is sending the drawing commands). From the
  profiler's samples, which say where the processor time is but cannot see the blocking: the drawing
  library cutting shapes 60, 67, 54; the rest of the drawing library 32; its calls into the browser 16;
  the browser 16; Flutter 7; the app's own code under 1 (the second trace). Two frames a second at this
  cost fill the second: the main thread is busy 100% of the time on these screens at 4x.
  Run to run, the same screen's processor time differs by up to about 25% (night: 235 and 149).
- **Screen changes cost more per frame**: 296 to 558 ms of processor per frame at 4x (table 296 to 330, set-up
  448 to 558, deal 322 to 397, card to night 400 to 528), from three traced games at 4x (card to night: two; the
  first trace was cut short before it). Flutter's build and layout 49 to 96 and picture uploads up to 103
  (second trace).
- **Small everywhere in a game**: garbage collection, compiling, picture decoding on the main thread
  (each under 3% of any moment), and the app's own code (2% or less).
- **A touch to the first change on screen** (one frame must be drawn first): 184 to 436 ms not slowed,
  330 to 2035 ms at 4x (one game at 1x, three at 4x). The slowest are holding the card (1479 ms median at 4x, 682 to 1666) and night picks.
- **Not measured**: at 2x, 4x and 6x holding "My night" on the talk screen shows nothing within 1.5 s, so
  the run stops there (issue #250's kind). Vote and the end board have times at 1x only and no trace.
- **Memory** over a one-game run (about 2.5 minutes): the script heap peaks at 57 to 70 MB, the drawing
  library's own memory grows from 34 MB at the first screen to 67 MB. Graphics memory is not measured.
  These come from untraced one-game runs made before the memory sample became trace-only; from now on
  memory comes only from runs made with `--trace`.

### Shown by switching things off

Main with one thing switched off by a build flag (measuring only, never shipped), one traced game each at
4x. Card screen at rest, ms per frame:

| build | busy a frame | processor | of it cutting shapes | blocked on graphics |
|---|---|---|---|---|
| main (three traces) | 424 to 472 | 169 to 187 | 54 to 67 | 255 to 302 |
| torn edges drawn as plain rectangles | 312 | 117 | 0 | 195 |
| that, and no shadows | 199 | 84 | 0 | 115 |
| paper grain off | 344 | 123 | 28 | 221 |

The same holds on the night screen (processor 149 to 235 on main, 105 with plain edges) and the card-to-night change
(400 to 528 on main, 166 with plain edges and no shadows). The switched-off builds are single runs: read a
difference under about 25% as none. Shadows off alone could not be played past set-up.

Why: a torn edge (`DeckleBorder`) is a many-cornered path, its shadow is six more copies of it, and the web
engine builds every path again on each frame (its lazy path class frees them when the frame ends), so the
drawing library cuts each one again on the processor every frame and sends the result to the graphics chip.

## Ranked causes

1. **Torn edges and their shadows are cut again on every frame.** Over half of a frame on the card screen
   (busy 424 to 472 ms a frame on main, 199 without them at 4x; processor 169 to 187, then 84). The processor part carries over to a phone.
2. **The clock's tick draws the whole screen 2 or 3 times a second** on card, night, talk and vote: 2 times
   about 450 ms fills every second at 4x. One draw a tick would halve it; this carries over.
3. **Being blocked on the graphics process** is 255 to 302 of each frame in the lab. It falls with less drawing (115 with
   plain edges and no shadows). What it is on a real chip needs the owner's phone.
4. **A repeat open is 3.4 s of processor work at 4x** (1.1 s not slowed); a first visit fetches 3.9 MB.
5. **A screen change costs 300 to 560 ms of processor per frame at 4x**: Flutter building the new screen,
   pictures uploaded the first time they show, and cause 1 again.
