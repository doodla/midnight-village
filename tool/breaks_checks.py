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
        name="try_it_build_touches_the_default_app",
        promise="the-wall",
        why="the try-it step deletes the default app's service worker instead of its own"
        " copy's: the live app changes for a link nobody opened",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                'rm -f "$work/flutter_service_worker.js"',
                "rm -f build/web/flutter_service_worker.js",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_try_it_build.py",),
    ),
    Break(
        name="classic_cross_origin_isolated",
        promise="the-wall",
        why="vercel.json gives /classic/ the default app's COOP and COEP headers: the"
        " build as it was is no longer served as it was",
        edits=(Edit("frontend/vercel.json", '"/((?!classic/|classic$|', '"/((?!'),),
        tests=(f"{GUARDRAILS}/test_vercel_routes.py",),
    ),
    Break(
        name="the_default_app_not_cross_origin_isolated",
        promise="the-wall",
        why="vercel.json drops the default app's COOP header: the page is not isolated, so"
        " every phone draws on the JavaScript build, never on its own thread",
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
        why="the deploy builds the default as JavaScript only: nobody draws with"
        " WebAssembly on its own thread",
        edits=(
            Edit(
                "frontend/tool/vercel_build.sh",
                "flutter build web --wasm --release",
                "flutter build web --release",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::TheDefaultBuildIsAsItWas"
            ".test_flutter_is_asked_for_todays_default_build_then_each_link",
        ),
    ),
    Break(
        name="classic_is_not_the_build_it_was",
        promise="the-wall",
        why="/classic/ is built with the files served from the app (no CDN): not the"
        " build the default was",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                '"classic | |"',
                '"classic | --no-web-resources-cdn |"',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::TheDefaultBuildIsAsItWas"
            ".test_classic_is_asked_for_the_build_the_default_was",
        ),
    ),
    Break(
        name="a_failed_default_build_still_deploys",
        promise="the-wall",
        why="the deploy script carries on after a failed step: a default that failed to"
        " build deploys whatever is left, with the links",
        edits=(
            Edit(
                "frontend/tool/vercel_build.sh", "set -euo pipefail", "set -uo pipefail"
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::TheDefaultThatFailsToBuildStopsTheDeploy"
            ".test_vercel_build_fails_before_any_link",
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
            f"{GUARDRAILS}/test_try_it_build.py"
            "::TheDebugToolbarInTheDefaultsWebAssemblyAloneStopsTheDeploy.test_vercel_build_fails",
        ),
    ),
    Break(
        name="a_failed_try_it_link_stops_the_deploy",
        promise="the-wall",
        why="a try-it link that fails to build stops the whole deploy: the default app,"
        " already built, never reaches the players",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                'left_out "$name" "flutter build web failed"\n    continue',
                "exit 1",
            ),
            Edit("frontend/tool/vercel_build.sh", ' || echo "TRY-IT FAILED:', ' #"'),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::ALinkThatFailsToBuildIsLeftOut"
            ".test_the_default_deploys_without_it_and_the_other_links_with_it",
        ),
    ),
    Break(
        name="a_try_it_link_ships_the_debug_toolbar",
        promise="the-wall",
        why="a try-it link built with the /debug toolbar is served to anyone who opens it",
        edits=(
            Edit(
                "frontend/tool/try_it_build.sh",
                'if ! bash tool/check_release_has_no_debug.sh "$work"; then',
                "if false; then",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_try_it_build.py::ALinkWithTheDebugToolbarIsLeftOut"
            ".test_the_default_deploys_without_it",
        ),
    ),
    Break(
        name="the_try_it_check_takes_the_default_page",
        promise="the-wall",
        why="the check after a deploy passes a try-it link whose address answers the"
        " default app's page: a link that was never built looks fine",
        edits=(
            Edit(
                "tool/deployed_try_it.py",
                "if f'<base href=\"{base}\">'.encode() not in raw:",
                "if False:",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_a_try_it_link_answered_with_the_default_apps_page_fails",
        ),
    ),
    Break(
        name="the_try_it_check_ignores_the_links_commit",
        promise="the-wall",
        why="the check after a deploy passes a try-it link built from another commit",
        edits=(
            Edit(
                "tool/deployed_try_it.py",
                "if status != 200 or served != commit:",
                "if status != 200:",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_a_try_it_link_built_from_another_commit_fails",
        ),
    ),
    Break(
        name="the_deployed_check_takes_the_app_unisolated",
        promise="the-wall",
        why="the check after a deploy wants the app's page with no isolation headers: a"
        " live app drawing on the JavaScript build for everyone passes",
        edits=(
            Edit(
                "tool/deployed_try_it.py",
                'pages = [("the app", "/", "/", ISOLATED), ("the app", "/join/ABCD", "/", ISOLATED)]',
                'pages = [("the app", "/", "/", {}), ("the app", "/join/ABCD", "/", {})]',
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
                "tool/deployed_try_it.py",
                "if status != 200 or not raw.startswith(WASM):",
                "if status != 200:",
                within="check",
            ),
        ),
        tests=(
            "backend/tests/core/test_deployed_check.py"
            "::test_an_app_deployed_without_its_webassembly_build_fails",
        ),
    ),
)
