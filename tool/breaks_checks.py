# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the fast checks `just check` runs (tool/check_file_sizes.py,
astral_only.py): part of breaks_tools.TOOLS (tool/prove_guards.py)."""

import re
from pathlib import Path

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
# Flutter's pin, read the way the guard reads it, so the break below still applies after
# the pin moves.
# This file is also read alone, outside the repository (tool/breaks_rules.py reads the
# base's list of breaks from a temporary folder): no pubspec there, and no pin is needed.
_PUBSPEC = Path(__file__).resolve().parents[1] / "frontend" / "pubspec.yaml"
PIN = re.search(
    r"(?m)^  flutter: (\d+\.\d+\.\d+)",
    _PUBSPEC.read_text() if _PUBSPEC.is_file() else "",
)

CHECKS: tuple[Break, ...] = (
    Break(
        name="file_size_limit_raised",
        promise="files-under-600",
        why="the size check allows 700 lines",
        edits=(Edit("tool/check_file_sizes.py", "LIMIT = 600", "LIMIT = 700"),),
        tests=(f"{GUARDRAILS}/test_file_sizes.py",),
    ),
    Break(
        name="a_replaced_python_tool_passes",
        promise="guards-hold",
        why="the Astral-only check finds a replaced linter or an install uv did not run"
        " and passes anyway",
        edits=(
            Edit(
                "tool/astral_only.py",
                "    return 1 if found else 0",
                "    return 0",
                within="main",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_astral_only.py",),
    ),
    Break(
        name="ty_skips_the_migrations",
        promise="guards-hold",
        why="ty.toml excludes backend/**/migrations: a hand-written data migration, which"
        " runs against the live database, has no type check",
        edits=(
            Edit(
                "ty.toml",
                'exclude = ["frontend/tool/layers/s04_layers2.py"',
                'exclude = ["backend/**/migrations", "frontend/tool/layers/s04_layers2.py"',
            ),
        ),
        tests=(f"{GUARDRAILS}/test_checkout_whole.py",),
    ),
    Break(
        name="the_guards_step_reads_no_description",
        promise="the-wall",
        why="the prove-guards step is not given the pull request's description: a pull"
        " request that removes a break and says why in it still fails (#332)",
        edits=(
            Edit(
                ".github/workflows/backend-tests.yml",
                "        env:\n          PR_BODY: ${{ github.event.pull_request.body }}\n"
                "        run: just prove-guards",
                "        run: just prove-guards",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::TheDescriptionReachesWhatReadsIt"
            ".test_every_step_that_reads_the_description_is_given_it",
        ),
    ),
    Break(
        name="no_pr_body_reads_as_not_on_github",
        promise="the-wall",
        why="a pull request's step not given PR_BODY is taken for a builder's machine:"
        " an edited guard or more words pass with a reminder",
        edits=(
            Edit(
                "tool/guard_edits.py",
                'return env.get("PR_BODY", ""), "" if "PR_BODY" in env else NOT_GIVEN',
                'return env.get("PR_BODY"), ""',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_guard_edits.py::GuardEdits"
            ".test_a_pull_requests_step_not_given_the_description_fails",
            f"{GUARDRAILS}/test_words_added.py::WordsAdded"
            ".test_a_pull_requests_step_not_given_the_description_fails",
        ),
    ),
    Break(
        name="the_handover_leaves_out_a_removed_break",
        promise="the-wall",
        why="the hand-over lists only edited guard files: a removed break's line is"
        " learned from a red check on GitHub (#332)",
        edits=(
            Edit(
                "tool/handover_file.py",
                'breaks = found.get("breaks", [])',
                "breaks = []",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_handover.py::TheFile"
            ".test_a_removed_break_needs_its_line_like_a_guard",
        ),
    ),
    Break(
        name="the_default_app_not_cross_origin_isolated",
        promise="the-wall",
        why="vercel.json drops the app's COOP header: the page is not isolated, so"
        " every phone draws on the page's main thread, never on its own drawing thread",
        edits=(
            Edit(
                "frontend/vercel.json",
                '{ "key": "Cross-Origin-Opener-Policy", "value": "same-origin" },',
                "",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_vercel_routes.py",),
    ),
    Break(
        name="the_default_built_without_webassembly",
        promise="the-wall",
        why="the deploy builds the app as JavaScript only: nobody draws with"
        " WebAssembly on its own thread",
        edits=(
            Edit(
                "frontend/tool/vercel_build.sh",
                "flutter build web --wasm --release",
                "flutter build web --release",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_vercel_build.py::TheDefaultBuild"
            ".test_flutter_is_asked_for_one_webassembly_build_with_the_javascript_beside_it",
        ),
    ),
    Break(
        name="a_failed_default_build_still_deploys",
        promise="the-wall",
        why="the deploy script carries on after a failed step: an app that failed to"
        " build deploys whatever is left",
        edits=(
            Edit(
                "frontend/tool/vercel_build.sh", "set -euo pipefail", "set -uo pipefail"
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_vercel_build.py::ABuildThatFailsStopsTheDeploy"
            ".test_vercel_build_fails_and_names_no_commit",
        ),
    ),
    Break(
        name="the_toolbar_check_reads_only_the_javascript",
        promise="the-wall",
        why="the toolbar check reads main.dart.js only: the /debug toolbar inside the"
        " WebAssembly build, which most phones run, ships",
        edits=(
            Edit(
                "frontend/tool/check_release_has_no_debug.sh",
                'if grep -rqF -- "$MARKER" "$OUT"; then',
                'if grep -qF -- "$MARKER" "$OUT/main.dart.js"; then',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_vercel_build.py"
            "::TheDebugToolbarInTheWebAssemblyAloneStopsTheDeploy.test_vercel_build_fails",
        ),
    ),
    Break(
        name="a_failed_webassembly_start_stays_on_the_launch_mark",
        promise="the-wall",
        why="the page no longer starts the JavaScript build when the WebAssembly one"
        " fails to start: a phone whose browser cannot run it sees the launch mark forever",
        edits=(
            Edit(
                "frontend/web/flutter_bootstrap.js",
                "_flutter.loader.load({ config: { renderer: 'canvaskit' } });",
                "",
            ),
        ),
        command=("frontend/tool/web_smoke/bootstrap.test.cjs",),
        expect="fails to start starts the JavaScript one",
    ),
    Break(
        name="a_failed_webassembly_start_goes_unreported",
        promise="the-wall",
        why="the page starts the JavaScript build without flagging it: phones whose"
        " WebAssembly build fails to start look, in the field report, like phones the"
        " loader sent to JavaScript, and nobody hears of it",
        edits=(
            Edit(
                "frontend/web/flutter_bootstrap.js",
                "window.mvWasmStartFailed = true;",
                "",
            ),
        ),
        command=("frontend/tool/web_smoke/bootstrap.test.cjs",),
        expect="flagged for the field summary",
    ),
    Break(
        name="the_deployed_check_takes_the_app_unisolated",
        promise="the-wall",
        why="the check after a deploy takes the app's page with no isolation headers: a"
        " live app drawing on the page's main thread for everyone passes",
        edits=(
            Edit(
                "tool/deployed_drawing_thread.py",
                "if seen != ISOLATED:",
                'if "Cross-Origin-Embedder-Policy" not in seen:',
                within="check",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py::test_the_app_without_its_isolation_fails",
        ),
    ),
    Break(
        name="the_deployed_check_takes_any_main_dart_wasm",
        promise="the-wall",
        why="the check after a deploy takes the page Vercel answers for a missing"
        " main.dart.wasm as the WebAssembly build",
        edits=(
            Edit(
                "tool/deployed_drawing_thread.py",
                "if wasm and (status != 200 or not raw.startswith(WASM)):",
                "if wasm and status != 200:",
                within="check",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_an_app_deployed_without_its_webassembly_build_fails",
        ),
    ),
    Break(
        name="the_deployed_check_skips_the_drawing_engines",
        promise="the-wall",
        why="the check after a deploy reads only main.dart.* from the build config: a"
        " deploy missing skwasm or CanvasKit, which no phone can draw without, passes",
        edits=(
            Edit(
                "tool/deployed_drawing_thread.py",
                'for name in ENGINE.get(build.get("renderer"), ()):',
                "for name in ():",
                within="files",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_each_file_the_build_config_names_must_be_served_as_itself",
        ),
    ),
    Break(
        name="a_flutter_setup_with_its_own_version",
        promise="the-wall",
        why="a workflow sets up Flutter from its own version instead of the pubspec's pin:"
        " that job tests another Flutter than the app ships on",
        edits=(
            Edit(
                ".github/workflows/android-download.yml",
                "flutter-version-file: frontend/pubspec.yaml",
                'flutter-version: "stable"',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_every_flutter_setup_reads_the_pubspec",
        ),
    ),
    Break(
        name="the_web_build_reads_the_pin_its_own_way",
        promise="the-wall",
        why="the Vercel build reads Flutter's version with its own line instead of"
        " flutter_pin.sh: the first `flutter:` line of the pubspec, which may not be the pin",
        edits=(
            Edit(
                "frontend/tool/vercel_build.sh",
                "bash tool/flutter_pin.sh pubspec.yaml",
                "sed -n 's/^  flutter: *//p' pubspec.yaml",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_scripts_that_fetch_flutter_use_the_reader",
        ),
    ),
    Break(
        name="the_pin_reader_takes_any_flutter_line",
        promise="the-wall",
        why="flutter_pin.sh reads a `flutter:` line outside `environment:` (the SDK"
        " dependency's): the pin it hands Vercel and the bootstrap may be no version",
        edits=(
            Edit(
                "frontend/tool/flutter_pin.sh",
                "inside && /^[[:space:]]+flutter:/",
                "/^[[:space:]]+flutter:/",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_reader_takes_the_environment_pin_and_nothing_else",
        ),
    ),
    Break(
        name="the_sdk_root_skips_the_shim",
        promise="the-wall",
        why="tool/flutter_root.sh takes the shim's own folder for the SDK: the commit"
        " gate keys a pass on no Flutter, the tap/hold check reads no hold time",
        edits=(
            Edit(
                "tool/flutter_root.sh",
                'if [ "$(basename "$real")" = flutter_shim.sh ]; then',
                "if false; then",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_sdk_root_is_the_one_flutter_runs_here",
        ),
    ),
    Break(
        name="mains_pictures_kept_across_flutters",
        promise="the-wall",
        why="main's pictures are kept under a key without its Flutter: a branch that"
        " moves Flutter compares against pictures another Flutter drew",
        edits=(
            Edit(
                "tool/drawn_from.py",
                "    digest.update(flutter_version(flutter_for(pin_at(root, commit))).encode())\n",
                "",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_handover_pictures.py::DrawnFrom"
            ".test_main_keeps_its_key_until_a_file_it_is_drawn_from_changes",
        ),
    ),
    Break(
        name="an_apk_with_a_second_signer_passes",
        promise="the-wall",
        why="the Android build's signature check accepts an APK that a second key also"
        " signed",
        edits=(
            Edit(
                "frontend/tool/apk_signed_by_release_key.sh",
                "| tr 'A-F' 'a-f' | sort -u)\"",
                "| tr 'A-F' 'a-f' | sort -u | head -1)\"",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::ApkSignature"
            ".test_another_key_or_a_second_signer_fails",
        ),
    ),
    Break(
        name="flutters_version_written_twice",
        promise="the-wall",
        why="a doc states the Flutter version beside the pin: the next upgrade moves the"
        " pin and leaves the doc saying the old one",
        edits=(
            Edit(
                "docs/dev/environment.md",
                None,
                f"\nThe container runs Flutter {PIN.group(1) if PIN else 'unknown'}.\n",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_workflows.py::FlutterPin"
            ".test_the_pin_is_written_in_no_other_tracked_file",
        ),
    ),
)
