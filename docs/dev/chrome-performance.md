# Chrome performance

Goals #268, experiments #542 and [24 December baseline](https://github.com/doodla/midnight-village/blob/d53d13c/docs/dev/chrome-performance.md).

## Does this build meet the targets?

Read the target table first. A completed run can miss. Replay with
`python tool/phone_frames/bar.py /tmp/host.json` (0 passes the named scope,
1 misses or has gaps, 2 invalid or no data). Check host, guest and scroll separately.
Repeat with `--tap-ms 0` to request immediate lift (default 70 ms). Holds keep their length.

Project limits in `bar.py` include [100 ms feedback](https://web.dev/articles/rail)
and a [60 Hz](https://docs.flutter.dev/perf/ui-performance) drawing budget. Each sustained
tap, drag or transition needs a worker p95 within 16.67 ms. Under ten draws is sparse.
Keep misses. Require a 2xx for `lock: true` and the new vote count. Picks cannot qualify.

## Repeat a player’s game

Stop builds and tests. Alternate builds in both orders in one browser at a time.
Keep browser, server, seed, device and network fixed. Use fresh output paths.

```sh
just phone-frames --table owners --games 2 --width 390 --dpr 1.5 --cpu 4 --memory --out /tmp/host.json
just phone-frames --table eight --guest --width 390 --dpr 1.5 --cpu 4 --memory --out /tmp/guest.json
just phone-frames --deck-scroll --table owners --width 390 --dpr 1.5 --cpu 4 --memory --out /tmp/deck.json
just phone-frames --openings --runs 3 --cpu 4 --net phone --out /tmp/open.json
```

Repeat at native density and with `four` and `wakers`. Phone network adds 150 ms,
9 Mbit/s down and 3 up. Openings restart Chrome with the service worker. Check the first
complete picture. An engine frame can precede it.

`--deck-scroll` checks three round trips and the next tap. Each drag targets 45 moves
in 750 ms and a 125 ms hold. `drag_ms` ends at lift. Drawing and capture include settling.

## Read the evidence

Check `ran`, counts and misses. Lost steps, expired waits or traces invalidate the summary.

| Reading | Meaning |
| --- | --- |
| `tap.contact_ms` | Actual down to lift. `held_ms` is requested. |
| `tap.first_ms` | Down to first visible change on the control. |
| `tap.answer_ms` | First sustained match of a new mapped answer. Blank if uncertain. |
| Transitions | `trigger_done_ms` includes the bots’ actions. `answer_ms` times the new words. `content_ms` times the last substantial change. All start together. |
| `tap.final_ms` | Last substantial change. Holds skip answer and final limits. |
| `tap.server_ms`, `tap.action_2xx_ms` | First reply, first successful action. `tap.actions` splits WS and HTTP. |
| Callbacks | Page time through the next task. Several can share a frame. |
| Drawing | Skwasm request through worker reply. Both must fall inside the moment. |
| Capture gaps | Screencast intervals including holds. |
| [Event Timing](https://www.w3.org/TR/event-timing/) | Longest browser event per interaction, across the page. Entries below 16 ms can be absent. |
| Memory | JS heap and drawing Wasm capacity each second. Check process memory separately. |

Chrome here draws WebGL in software. CPU throttling applies to the page. Check display FPS
on a phone during deals, reveals, votes and rematches. Test large text, reduced motion and
backgrounding. Check no private art fetch gives a role away.

## Close the loop on phones

Save `just field-report --commit "$BASE" --renderer skwasm --groups 12 --json` privately.
Repeat with `--end end_board` and `--end hidden`. Summaries restart after hiding.
Repeat one host game and device profile in order A B B A.
Use `PHONE_FRAMES_DEFINES=FIELD_QUIET=true` with `just phone-frames --field-samples`.
Keep a separate output path each time. The recorder captures frame counts and numeric
vote data on loopback. Check the actual commits when local builds lack stamps.

```sh
python tool/phone_frames/field_ratio.py --base "$BASE" --device 'android chrome' \
  /tmp/live.json /tmp/a1.raw.json /tmp/b1.raw.json /tmp/b2.raw.json /tmp/a2.raw.json
```

Scale the matched group’s share of voting frames over 50 ms by each lab ratio.
Check both orders, counts and partial games. Software graphics limit transfer to phones.
A request ending can precede applying the reply. The next Flutter frame cannot prove
visible confirmation. Check network delay on each transport. Recheck after release.

[Web Vitals](https://web.dev/articles/vitals) require field p75 by device class
(INP ≤200 ms, LCP ≤2.5 s, CLS ≤0.1). Leave unknowns open. Flutter frames and lab
estimates cannot certify them.

## Find the cost

Use `--list` to choose `--moments`. Set `PHONE_FRAMES_FRONTEND` to another checkout’s frontend.
The default uses the release Wasm build and headers. See `tool/phone_frames/build_kind.sh`
for flags, header overrides and `PHONE_FRAMES_BUILD=js`. Compare builds with `just speed-verdict`.

For names, set `PHONE_FRAMES_FLAGS=--no-strip-wasm` and add `--trace t.json`. Run
`tool/chrome_bench/causes.py f.raw.json t.json --wasm-symbols <build>/canvaskit/skwasm.js.symbols`.
For JS use `--source-maps` and supply `--map` plus CanvasKit symbols. Phases overlap.
Missing pages stay visible. Exit 3 means partial coverage, 2 means no match.
[Chrome](https://developer.chrome.com/docs/devtools/performance/reference#frames) can both drop
a frame and show a partial update. Count each presentation once. Retime without tracing.

Follow Flutter’s [performance](https://docs.flutter.dev/perf/best-practices),
[web profiling](https://docs.flutter.dev/perf/web-performance),
[startup](https://docs.flutter.dev/deployment/web#reduce-cold-start-latency) and
[Wasm](https://docs.flutter.dev/platform-integration/web/wasm) guidance. Pin improvements with
`recordWork` in widget tests. From `frontend/`, compare all fixtures with
`flutter test --no-pub --dart-define=ENV=dev --dart-define=PROBE_OUT=build/work.json test_screens/catalogue_probe.dart`.
This counts Flutter work on a simulated clock.
