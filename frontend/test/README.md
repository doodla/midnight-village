# Frontend tests

`just flutter-test` runs everything under `frontend/test` (`--dart-define=ENV=dev --exclude-tags e2e`).
Two suites live outside it on purpose: `frontend/test_e2e` (the live-backend harness,
`just test-harness`, `docs/dev/debug-harness/contract.md`) and `frontend/test_screens` (the
screen gallery, films and the cold-read pack). Server payloads in tests:
`frontend/test/helpers/contract/README.md`. What a test holds is in its own header.

## Rules for every test

- Press with `pressLikeAFinger` (`frontend/test/helpers/finger.dart`): a plain `tester.tap` on
  anything that takes a tap fails. The press takes real time, so a fixture says what the server
  holds after an action when that action reaches it (`http.answerEach`), and a test counting a
  tap's requests counts from the lift (`pressLikeAFinger(beforeLift:)`).
- A picture that is not a file of the app, or whose bytes do not decode, fails the test that
  draws it (`frontend/test/flutter_test_config.dart`). The real fonts are loaded; `Roboto` is a
  Figtree stand-in and nothing is fetched.
- A test that asserts words reads them from the app's copy, never a typed copy of them; a
  literal only where the test means to pin that wording.
- No sleeps: a fake clock, or a bounded wait on the condition.
- Lists of what does not hold yet (`not_yet_swept.dart`, `restNotYet`, `settled_not_yet.dart`,
  `_notYetSwept`) only shrink.
- Goldens: one set in `frontend/test/design_system/goldens`, made on Linux and skipped
  elsewhere (`dart_test.yaml`); `just flutter-golden-update` on Linux or from CI.

## The screen sweep

Every state in `frontend/test_screens/screen_catalogue.dart` is reached through the server's own
payloads and swept (`frontend/test/screen_cases`, `frontend/test/helpers/screen_sweep.dart`) at
every phone and text size: nothing overflows, throws or is cut, every name is whole and
uncovered, the main action is on screen, unscrolled, uncovered, labelled and 48 to touch. The
one opt-out is `SweepPlan.noMainAction(why)`. Every state is also held to the stage clock
(`frontend/test/helpers/stage_clock.dart`) and watched at rest
(`frontend/test/helpers/still_screen.dart`: no frame but from a source on `restSources`). A
sweep renders in the screen's own dress (`sweep_dress_test.dart`). Every place the app waits
and every request that can fail has a state in the catalogue.

## Guards on the look

- `type_guard_test.dart` fails any font size, weight, family or `TextStyle(` outside
  `frontend/lib/design_system/skin`; a new size is a role with a cap in `shadow_paper.dart`
  (`skin_contract_test.dart` holds the caps).
- `raw_values_test.dart` compares screen code with the merge base: no new raw values.
- `haptics_only_here_test.dart` fails any `HapticFeedback` outside `Haptics`.
- `asset_release_test.dart` fails when a file of the last release is gone from the bundle
  without an `ArtSet.retired` copy or a dated `removedOnPurpose` entry.

## The web integration test and the built page

`just test-integration-ci` drives `frontend/integration_test/auth_flow_test.dart` in headless
Chrome (chromedriver of Chrome's own version on port 4444; `docs/dev/environment.md`). In a real
browser `pumpAndSettle` can return halfway through a tap's requests: wait with
`tester.pumpUntilFound(finder)` (`frontend/integration_test/helpers/navigation_helpers.dart`).

`just web-smoke` (`frontend/tool/web_smoke/`, CI job "Web page smoke") builds the release page
and opens it in Chromium as Vercel serves it (`routes.cjs` walks `frontend/vercel.json` with
Vercel's own `@vercel/routing-utils`; `just web-smoke-setup` installs it): first visit, return,
a deploy, a table's link, 404s and an open tab renewing itself.

## Films and pictures (`frontend/test_screens`, not part of `just flutter-test`)

- `just screens [width] [report|strict]`: every catalogue state to `frontend/build/screens/`,
  each beside its mock, with a summary of overflows, cut text and text under the reading floor.
- `just scene-frames`: the dusk and the dawn, eight frames each.
- `just night-frames`: the night board's pick and candle.
- `just vote-frames`, `just vote-pictures`: the vote's pick and lock; the vote at several sizes.
- `just card-frames`: your card turning over.
- `just end-pictures`, `just end-reveal-frames`, `just end-night-frames`, `just end-link-pictures`:
  the end board, its reveal, "What happened" and its links.
- `just loading-clips`: four waits as looping WebPs.
- `just contact-sheet <folder>`: one sheet of a folder of PNGs.

The browser check of the scenes is `tool/scene_web_check.sh [outdir]`: it builds
`frontend/test_screens/scene_demo_main.dart` and prints `requestAnimationFrame` deltas at 1x and
4x CPU throttle (`tool/scene_web_measure.js`). Headless Chrome in the cloud container has no GPU,
so compare with a run of an earlier commit made the same day.

- `/debug` route (dev-only, gated by const `Env.isDev` so it tree-shakes out of prod) — the debug toolbar:
  spin up a table, switch player perspectives, god panel, auto-drive everyone but the phone shown
  (ready, keep their card, vote someone, through `DebugTableController.stagedAs`; fire the pending timer), reset learned cues.
  Core lives in `frontend/lib/core/debug`.
