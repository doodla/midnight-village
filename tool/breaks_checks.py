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
        name="the_whole_app_cross_origin_isolated",
        promise="the-wall",
        why="vercel.json gives every address the try-it link's COOP and COEP headers:"
        " the default app's cross-origin pictures and scripts would be refused",
        edits=(Edit("frontend/vercel.json", '"/next{/(.*)}?"', '"/(.*)"'),),
        tests=(f"{GUARDRAILS}/test_vercel_routes.py",),
    ),
)
