# Chrome performance

Goals #268, experiments #542 and [24 December baseline](https://github.com/doodla/midnight-village/blob/d53d13c/docs/dev/chrome-performance.md).

## Does this build meet the targets?

Score host, guest and scroll separately. `python tool/phone_frames/bar.py /tmp/host.json`
exits 0 for a pass, 1 for misses or gaps, 2 for invalid or empty. Retest immediate
lift with `--tap-ms 0` (default 70 ms). Holds keep their length.

Target [100 ms feedback](https://web.dev/articles/rail) and
[60 Hz](https://docs.flutter.dev/perf/ui-performance). Each tap, drag or transition
with ≥10 draws needs worker p95 ≤16.67 ms. Every complete gameplay draw,
even at rest, must return within 100 ms. Still screens need no draws.
Ready and Vote require the seal, count, stored intent and 2xx (`lock: true` for Vote).
On threaded Wasm a draw must start and finish between send and match.

## Repeat a player’s game

Run A B B A alone. Match browser, server, seed, device and network.
Remap per build, density and table.

```sh
just phone-frames --table owners --games 2 --width 390 --dpr 1.5 --cpu 4 --memory --out /tmp/host.json
just phone-frames --table eight --guest --width 390 --dpr 1.5 --cpu 4 --memory --out /tmp/guest.json
just phone-frames --deck-scroll --table owners --width 390 --dpr 1.5 --cpu 4 --memory --out /tmp/deck.json
just phone-frames --openings --runs 3 --cpu 4 --net phone --out /tmp/open.json
```

Try full DPR, `four`, `wakers`. Chrome’s 150 ms at 9/3 Mbit/s can skip WS.
Use `--api-link` on both games for 75 ms each way on API HTTP and WS.
Openings restart Chrome with a worker. Check the form. LCP may be a logo.
Tap after three deck round trips. Drags target 45 moves in 750 ms then
125 ms held. `drag_ms` ends at lift. Draws include settling.

## Read the evidence

Check `ran` and `runtime_by_page` (absent on old runs). Errors or crashes,
lost steps, timeouts and traces invalidate summaries. Console counts are diagnostic.

| Reading | Meaning |
| --- | --- |
| `tap.contact_ms` | Down to lift. `held_ms` is requested. |
| `tap.first_ms` | First visible control change. |
| `tap.answer_ms` | Sustained mapped answer, blank if uncertain. |
| Transitions | `trigger_done_ms` includes bots. `answer_ms` times words, `content_ms` the last substantial change. |
| `tap.final_ms` | Last substantial change except holds. |
| `tap.held` | Face or report (≤1 s), span, time left, then `cover_ms` to mapped cover after lift. Remap old runs. |
| `tap.server_ms`, `tap.action_2xx_ms` | First reply, first success. A 4xx cannot start a count change. Check `tap.actions` for retries. |
| Callbacks | Page time through the next task. Several can share a frame. |
| Drawing | Skwasm request through worker reply. Both must fall inside the moment. |
| Capture gaps | Screencast intervals including holds. |
| [Event Timing](https://www.w3.org/TR/event-timing/) | Longest event per interaction. Under 16 ms may be missing. |
| Memory | JS heap and drawing Wasm capacity each second. Check process memory too. |

Chrome uses software WebGL and page CPU throttling. Check phone FPS on deals,
reveals, votes and rematches. Test large text, reduced motion, backgrounding
and role privacy during fetches.

## Close the loop on phones

Repeat A B B A on unstamped host builds with
`PHONE_FRAMES_DEFINES=FIELD_QUIET=true just phone-frames --field-samples`.
Verify build order. Equal program sizes cannot prove identity.
Keep reports private. Hiding resets counters, even midgame.

```sh
live=$(mktemp)
just field-report --commit "$BASE" --renderer skwasm --groups 12 --end end_board --json > "$live"
python tool/phone_frames/field_ratio.py --base "$BASE" --device 'android chrome' \
  "$live" /tmp/a1.raw.json /tmp/b1.raw.json /tmp/b2.raw.json /tmp/a2.raw.json
```

Scale each order’s share above 50 ms. Repeat with `--over 100`. Counts
can rise as shares fall. `vote_windows` counts end summaries spanning both
vote transitions once. Scale slow frames per round separately when both
edges also appear in each lab game. Compare revotes and duration.
Check `vote_counts` for routes, failures and lost taps. Repeat independent
games. Recheck on phones after release.

[Web Vitals](https://web.dev/articles/vitals) require field p75 by device class
(INP ≤200 ms, LCP ≤2.5 s, CLS ≤0.1). Compare individual lab visits separately.

```sh
dir=$(mktemp -d)
npm install --prefix "$dir" --ignore-scripts web-vitals@6.2.3
just phone-frames --vitals-js "$dir/node_modules/web-vitals/dist/web-vitals.iife.js"
```

## Find the cost

Use `--list` to choose `--moments`. Set `PHONE_FRAMES_FRONTEND` to another checkout’s frontend.
The default uses the release Wasm build and headers. See `tool/phone_frames/build_kind.sh`
for flags, header overrides and `PHONE_FRAMES_BUILD=js`.

`just speed-verdict origin/main --table eight --guest --require-targets`
compares first responses, checked results, confirmations and longest draws on a
controlled link. Only first responses count toward the trend. Held results
time content before lift. Add `--vitals-js` for page metrics. Failed runs,
missing evidence or missed candidate limits fail the check.

`just deal-effects [--guest]` names the graphics programs the deal still builds as it moves,
with and without the moments the table draws ahead.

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
