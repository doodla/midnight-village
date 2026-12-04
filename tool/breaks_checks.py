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
)
