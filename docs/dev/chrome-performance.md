# Chrome on a phone: the bench and the baseline

How the app runs in Chrome on an Android phone, measured. Baseline: main at `2e4b4b7`, 24 Dec 2026, the
WebAssembly build players get. The work on it, dearest first: issue #542.
The speed spec is issue #268; the real phones' own numbers come from `just field-report` (the lead runs it).

## The bench

All of it is headless Chrome on this machine: a phone-sized screen (411 or 412 wide, 2.625 device
pixels), the processor slowed 1, 2, 4 or 6 times, the network slowed (150 ms added, 9 Mbit/s down, 3 up).

- **A whole game, every moment timed**: `just phone-frames --cpu 4 --games 1 --out f.json`.
  A tap's first change is the picture on the screen, not the page's frame: in the build players get, the drawing
  thread's time is in it. A step is over once its last picture is on the screen, **an opening at its last change**
  (`tool/phone_frames/stillness.py`: a blinking caret is not one). A wait that ran out of time is marked in the table
  ("the wait gave up"). The run ends without a number when the phone ran another build than the one asked for
  (`tool/phone_frames/build_ran.py`).
- **What each moment was spent on**: run it with `PHONE_FRAMES_FLAGS=--no-strip-wasm` (the build keeps its functions'
  names; without them a phase is a dash) and `--trace t.json`, then
  `tool/chrome_bench/causes.py f.raw.json t.json --wasm-symbols <build>/canvaskit/skwasm.js.symbols`.
  It ends with the ranking: every moment's main-thread ms by phase of a frame, dearest first. Phases overlap: never add
  them up. For the JavaScript build give `--map <build>/main.dart.js.map` (made with `--source-maps`) and
  `--wasm-symbols <build>/canvaskit/chromium/canvaskit.js.symbols`.
  The raw file's `mem` has a traced run's memory once a second: ms, script heap, drawing library, in bytes.
  A traced run is slower: take names and shares from it, times from an untraced run.
- **Opening the app**: `just phone-frames --openings` (`tool/chrome_bench/openings.py`). An app already served, the live
  one too: `tool/chrome_bench/start.py`.
- **A change against main**: `just speed-verdict <base>`; or `PHONE_FRAMES_FRONTEND=<checkout>/frontend just phone-frames ...`
  measures another checkout the same way.
- **The words it looks for** are the measured app's own, by copy key (`tool/phone_frames/app_words.py`): a reworded
  control needs no bench edit.

### Other builds

Plain `just phone-frames` (and so `just speed-verdict` and `just play-through`) builds what players get: the WebAssembly
build, with the live build's flags and headers. `PHONE_FRAMES_BUILD=js` is the JavaScript build alone, what a browser
that cannot run the other gets; extra flags and other headers: `tool/phone_frames/build_kind.sh`.
One checkout, two builds, a verdict: `just speed-verdict HEAD HEAD --base-env PHONE_FRAMES_BUILD=js` (`--head-env` sets
the other side). "Across moments": slower on 16 of 16 is a shift, not "level".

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
- **What a step costs the main thread**: the table in issue #542 (measured before #487). The dearest: the deal, 3243 ms.
