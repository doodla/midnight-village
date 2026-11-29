# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the jobs, the heavy queue and the guardrail runner long checks run
in (tool/jobs.py, job_run.py, heavy.py, heavy_uses.py, guardrail_run.py,
.claude/hooks/poll_guard.py): part of breaks_tools.TOOLS (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
JOINING = f"{GUARDRAILS}/test_jobs.py::Joining"
JOINED = 'if state.get("files") == files and state.get("env") == env:'


def _job(name, why, edit, test) -> Break:
    return Break(name=name, promise="the-wall", why=why, edits=(edit,), tests=(test,))


JOBS: tuple[Break, ...] = (
    _job(
        "a_job_on_changed_files_returns_its_old_result",
        "a start after a file changed joins the job still running on the old files, and"
        " is told its PASSED for files that were never tested",
        Edit("tool/jobs.py", JOINED, 'if state.get("env") == env:', within="create"),
        f"{JOINING}.test_a_start_on_other_files_or_environment_never_gets_another_runs_result",
    ),
    _job(
        "a_job_in_another_environment_returns_its_result",
        "`TAP_HOLD_BREAK=1 just tap-hold` joins the run without the break and is told its"
        " PASSED",
        Edit(
            "tool/jobs.py", JOINED, 'if state.get("files") == files:', within="create"
        ),
        f"{JOINING}.test_a_start_on_other_files_or_environment_never_gets_another_runs_result",
    ),
    _job(
        "a_finished_job_hands_its_result_to_a_new_start",
        "a start is given the result of a job that already ended, though what it read"
        " outside the worktree's files may have changed since",
        Edit("tool/jobs.py", "if alive(path):", "if True:", within="running"),
        f"{JOINING}.test_a_finished_job_is_never_handed_to_a_new_start",
    ),
    _job(
        "a_second_ask_of_a_failing_job_waits_the_bound",
        "a job already said FAILING to one asker holds the next one the whole bound and"
        " exits 3, still running, instead of 1",
        Edit(
            "tool/job_run.py",
            'if failing_ends:\n                    return "FAILING"',
            "",
            within="follow",
        ),
        f"{GUARDRAILS}/test_jobs.py::Asking"
        ".test_a_failure_is_said_as_soon_as_it_is_printed_while_the_job_goes_on",
    ),
    _job(
        "a_run_that_never_started_says_queued_for_ever",
        "a job whose run never started is said QUEUED for ever instead of STOPPED",
        Edit(
            "tool/jobs.py",
            'if not run and time.time() - state["created"] < job_run.STARTING:',
            "if not run:",
            within="settle",
        ),
        f"{GUARDRAILS}/test_jobs.py::Asking.test_a_run_that_never_started_says_stopped",
    ),
    _job(
        "an_ask_after_an_edit_says_passed_for_old_files",
        "a helper edits while its job runs, as the brief says, asks at the end and is told"
        " PASSED, exit 0, for files nothing tested",
        Edit(
            "tool/jobs.py",
            'if fingerprint_of(now) == state.get("files"):',
            "if True:",
            within="since",
        ),
        f"{JOINING}"
        ".test_an_ask_on_files_changed_since_the_start_names_them_and_never_passes",
    ),
    _job(
        "a_foreground_call_may_wait_ten_minutes",
        "the poll guard measures a call's wait against the Bash tool's ten-minute cap, so"
        " a helper sits ten minutes past its prompt cache",
        Edit(
            ".claude/hooks/poll_guard.py",
            "limit = foreground.CALL_LIMIT_MS",
            "limit = 600000",
            within="too_long",
        ),
        f"{GUARDRAILS}/test_poll_guard.py::NoWaitPastTheBound"
        ".test_a_foreground_call_asking_for_ten_minutes_is_refused_and_told_the_job_way",
    ),
    _job(
        "a_flutter_recipe_shares_its_build_folders",
        "a `just screens` job is not seen to use its worktree's Flutter build folders, so"
        " it runs beside a flutter test that empties them",
        Edit(
            "tool/heavy_uses.py",
            "or (recipe and command[1] in frontend_recipes(root))",
            "or False",
            within="uses",
        ),
        f"{GUARDRAILS}/test_heavy.py::KeptApart"
        ".test_what_a_job_uses_is_read_from_its_command_and_its_folder",
    ),
    _job(
        "the_guardrail_runner_leaves_out_the_hook_tests",
        "the commit gate and GitHub run the guardrail tests without test_gate_routing.sh,"
        " so a commit that breaks the gate's own routing passes everywhere",
        Edit(
            "tool/guardrail_run.py",
            'found += [f"{SH_TESTS}/{p.name}" for p in (root / SH_TESTS).glob("test_*.sh")]',
            "",
            within="test_files",
        ),
        f"{GUARDRAILS}/test_guardrail_run.py::NoneLeftOut"
        ".test_in_this_repo_every_test_file_runs",
    ),
)
