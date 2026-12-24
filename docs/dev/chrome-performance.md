# Chrome on a phone: the bench and the baseline

How the app runs in Chrome on an Android phone, measured. Baseline: main at `2e4b4b7`, 24 Dec 2026, the
WebAssembly build players get. The work on it: `docs/dev/loop-perf.md`.
The speed spec is issue #268; the real phones' own numbers come from `just field-report` (the lead runs it).

## The bench

All of it is headless Chrome on this machine: a phone-sized screen (411 or 412 wide, 2.625 device
pixels), the processor slowed 1, 2, 4 or 6 times, the network slowed (150 ms added, 9 Mbit/s down, 3 up).

- **A whole game, every moment timed**: `just phone-frames --cpu 4 --games 1 --out f.json` (it existed).
- **What each moment was spent on**: add `--trace t.json`, then
  `tool/chrome_bench/causes.py f.raw.json t.json --map <build>/main.dart.js.map --wasm-symbols <build>/canvaskit/chromium/canvaskit.js.symbols`.
  It reads Chrome's own trace (a trace Chrome cut short is said, and a moment past its end has no numbers): the page's main thread by kind of work and by part of the app, the
  functions by name, and the graphics process's time. A build has a map when made with `--source-maps`.
  A traced run is slower: take names and shares from it, times from an untraced run.
- **Opening the app**: `tool/chrome_bench/start.py --app <origin> --cpu 4 --runs 5`
  (first visits and repeat visits, the files and bytes fetched; `--trace` says what the open was spent on).
- **A change against main**: `PHONE_FRAMES_FRONTEND=<checkout>/frontend just phone-frames ...` measures another checkout the same way.
- **The words it looks for** are the measured app's own, by copy key (`tool/phone_frames/app_words.py`).
  A reworded control needs no bench edit; a key the app lacks stops the run before the build, with one line naming the key and its file.

### Other builds

Plain `just phone-frames` builds the JavaScript build alone (dart2js, CanvasKit from the CDN).

- The default app (wasm, served cross-origin isolated): `just phone-frames --cpu 4 --games 1 --out f.json` with
  `PHONE_FRAMES_FLAGS="--wasm --no-web-resources-cdn"` and
  `PHONE_FRAMES_HEADERS="Cross-Origin-Opener-Policy: same-origin; Cross-Origin-Embedder-Policy: credentialless"`
- One checkout, two builds, a verdict: `just speed-verdict HEAD HEAD --head-env PHONE_FRAMES_FLAGS=... --head-env PHONE_FRAMES_HEADERS=...`
  with the two values above (`--base-env` sets the other side; each side gets only its own settings).
  "Across moments": slower on 16 of 16 is a shift, not "level".

The flags name the build's folder and are in its stamp; headers are not, since they do not change the build.
`PHONE_FRAMES_FLAGS` is split at spaces, no quotes; in
`PHONE_FRAMES_HEADERS="Name: value; Name: value"` a value cannot hold `;`.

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
Repeat visits of this build: not measured yet. (The JavaScript build, 3 Dec, on the live app at 4x: 6.0 s to the first picture on a first
visit, 3.4 s on a repeat one, all of it processor.)

## In a game

One untraced run and two traced ones, one game each, at 4x; the untraced and one traced run stopped at the
night pick, so what comes after it rests on one traced run (a trace slows the phone).

- **Every screen rests.** 0 frames in 3 s on the table, set-up and end board; 2 to 6 on 01, join, card,
  night, talk and vote (the clock's second, the sky). A resting clock screen costs the main thread 25 to 40 ms a second.
- **The main thread does not wait on graphics in a game**: the drawing thread does (nine tenths of its time, the lab's software drawing).
- **What a step costs the main thread** (traced, ms of work; paint = issuing the drawing, torn = torn paper's share of it).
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

- **Frames over 50 ms**: 1 to 6 in every step above, the worst 70 to 270 ms (a first visit's aside).
- **A touch to the first change on screen**: 0.3 to 0.75 s on most taps at 4x. Part is the lab's drawing: not a phone's number.
- **Memory**: the script heap peaks at 50 MB in one game; skwasm's own memory and several games in a row are not measured yet.

## Ranked causes

1. **The deal draws the same paper again on every frame**: 1.3 of its 3.2 s is paint.
2. **Opening**: on a first visit about 8 s of download, then about 2 s of processor work at 4x until the first screen is there.
3. **A tap builds and draws its whole screen again**: set-up 0.7 to 0.9 s a tap, with frames of 200 to 330 ms.
4. **Screen changes**: 1.0 to 1.7 s of work each, spread over build, layout, paint and picture decoding.
5. **Text is measured again** on each rebuild: 75 to 200 ms of most steps (163 of the 922 on set-up).

Of the causes ranked on 3 Dec (the JavaScript build), the clock no longer redraws its screen and the main thread
no longer waits on graphics; torn edges are cached but still issued again on every repaint.
