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
)
