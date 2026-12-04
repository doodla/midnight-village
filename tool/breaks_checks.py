# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the fast checks `just check` runs (tool/check_file_sizes.py,
astral_only.py): part of breaks_tools.TOOLS (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"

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
)
