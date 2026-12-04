# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the jobs, the heavy queue and the guardrail runner long checks run
in (tool/jobs.py, job_run.py, heavy.py, heavy_uses.py, guardrail_run.py, the hand-over's
run in handover_run.py and its pictures in handover_pictures.py and handover_sheet.py,
.claude/hooks/poll_guard.py), and of the Chrome bench's trace reader
(tool/chrome_bench/: a reader that splits time wrongly ranks the wrong cause first): part
of breaks_tools.TOOLS (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
JOINING = f"{GUARDRAILS}/test_jobs.py::Joining"
ONE_WRITER = f"{GUARDRAILS}/test_jobs.py::OneWriter"
LEFT = f"{GUARDRAILS}/test_guardrail_run.py::NothingLeftBehind"
HANDOVER = f"{GUARDRAILS}/test_handover_run.py"
PICTURES = f"{GUARDRAILS}/test_handover_pictures.py"
SHOTS = "tool/handover_pictures.py"
JOINED = 'if state.get("files") == files and state.get("env") == env:'


def _job(name, why, edit, test) -> Break:
    return Break(name=name, promise="the-wall", why=why, edits=(edit,), tests=(test,))


BENCH_TESTS = ".claude/guardrails/tests/test_chrome_bench.py"
BENCH_READER = "tool/chrome_bench/chrome_trace.py"

BENCH: tuple[Break, ...] = (
    Break(
        name="work_the_trace_reader_does_not_know_counts_as_the_apps_code",
        promise="the-wall",
        why="Chrome's own tasks and any event added later are reported as the app's"
        " script, so the app looks slow where the browser is",
        edits=(
            Edit(
                BENCH_READER, "    return OTHER", "    return SCRIPT", within="kind_of"
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::SplitterTest.test_work_the_splitter_does_not_know_is_other_never_the_apps_code",
        ),
    ),
    Break(
        name="a_moment_is_cut_from_the_trace_at_the_wrong_time",
        promise="the-wall",
        why="the page's clock is tied to the trace's with its sign flipped, so every"
        " moment reads another stretch of the game",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                'zero = ts - rec["markAt"] * 1000',
                'zero = ts + rec["markAt"] * 1000',
                within="moment_rows",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::MomentsTest.test_a_moment_is_cut_where_the_pages_clock_says",
        ),
    ),
    Break(
        name="the_worst_frame_is_the_quickest_one",
        promise="the-wall",
        why="a moment's worst frame is picked with min for max, so the frame shown as"
        " the cause is the one that cost least",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                "worst = max(frames",
                "worst = min(frames",
                within="moment_rows",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::MomentsTest.test_the_worst_frame_is_the_slowest_not_the_quickest",
        ),
    ),
    Break(
        name="a_moment_outside_the_trace_exits_clean",
        promise="the-wall",
        why="causes.py exits 0 though a moment asked for is not in the trace, so a"
        " caller reads a partly empty report as complete",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                "sys.exit(3 if any(",
                "sys.exit(0 if any(",
                within="main",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CausesMainTest.test_a_moment_outside_the_trace_exits_3_and_one_inside_exits_0",
        ),
    ),
    Break(
        name="a_trace_chrome_cut_short_is_not_said",
        promise="the-wall",
        why="the warning that Chrome cut the trace short is never printed, so missing"
        " numbers look like a bug in the run",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                "    if trace.partial:\n",
                "    if False:\n",
                within="main",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CausesMainTest.test_a_trace_chrome_cut_short_is_said_and_one_not_cut_is_not",
        ),
    ),
    Break(
        name="an_open_running_at_the_cut_is_said_to_have_no_first_frame",
        promise="the-wall",
        why="in a trace Chrome cut short, an open whose first frame was lost is listed as"
        " one that never reached a first frame, though the run printed one",
        edits=(
            Edit(
                BENCH_READER,
                '                if t.partial\n                else {"open": n, "first_frame": False}',
                '                if False\n                else {"open": n, "first_frame": False}',
                within="traced_opens",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CutAnywhereTest.test_a_cut_trace_says_what_the_whole_one_says_or_that_it_does_not_know",
        ),
    ),
    Break(
        name="graphics_busy_is_judged_from_the_moments_start",
        promise="the-wall",
        why="a moment that crosses the graphics thread's last event gets the busy time of"
        " only the part before it, a number too small and said as fact",
        edits=(
            Edit(
                BENCH_READER,
                "any(b > t.last_end() for t in gpus)",
                "any(a > t.last_end() for t in gpus)",
                within="Trace.gpu_busy",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CutAnywhereTest.test_a_cut_trace_says_what_the_whole_one_says_or_that_it_does_not_know",
            f"{BENCH_TESTS}::MomentsTest.test_graphics_busy_is_none_for_a_moment_crossing_the_graphics_end",
        ),
    ),
    Break(
        name="graphics_not_in_the_trace_is_printed_as_zero",
        promise="the-wall",
        why="a graphics time that is not known is printed as 0 ms, as if the graphics"
        " process did nothing",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                '"NOT IN THE TRACE" if ms is None else f"{ms} ms"',
                'f"{ms or 0} ms"',
                within="gpu_said",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CausesMainTest.test_the_graphics_line_says_the_number_or_that_it_is_not_in_the_trace",
        ),
    ),
    Break(
        name="an_open_outside_the_trace_gets_numbers",
        promise="the-wall",
        why="an open whose first frame is past the trace's end is read as a real"
        " open, with the numbers of whatever the thread did before the trace stopped",
        edits=(
            Edit(
                BENCH_READER,
                "if main is None or not t.holds(a, b, main):",
                "if main is None:",
                within="traced_opens",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::OpensTest.test_every_open_is_an_entry_numbered_in_the_order_opened",
        ),
    ),
    Break(
        name="drawing_thread_busy_is_judged_from_the_moments_start",
        promise="the-wall",
        why="a moment that crosses the drawing thread's last event in a cut trace gets"
        " the busy time of only the part before it, a number too small said as fact",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                "w is None or b > w.last_end()",
                "w is None or a > w.last_end()",
                within="drawing",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CutAnywhereTest.test_a_cut_trace_says_what_the_whole_one_says_or_that_it_does_not_know",
        ),
    ),
    Break(
        name="no_drawing_thread_is_printed_as_zero",
        promise="the-wall",
        why="a build that draws on the main thread is said to have a drawing thread"
        " that did nothing (0 ms), as if the worker were idle",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                '        return {**UNKNOWN, "no_drawing_thread": True}',
                '        return {**UNKNOWN, "worker_busy_ms": 0, "worker_kinds_ms": {},'
                ' "worker_groups_ms": {}}',
                within="drawing",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::CausesMainTest.test_the_drawing_thread_line_says_its_number_none_or_not_in_the_trace",
            f"{BENCH_TESTS}::MomentsTest.test_a_build_without_a_drawing_thread_says_so_never_zero",
        ),
    ),
    Break(
        name="an_answer_is_pictured_before_it_is_drawn",
        promise="the-wall",
        why="the map pass keeps the screen before the step as the step's answer (its"
        " words were in semantics, not yet drawn), so on a fast page the answer is"
        " 'on the screen before it began' and the run is lost",
        edits=(
            Edit(
                "tool/phone_frames/checks.py",
                "    if differs(before, now) <= ANSWER_DIFF:\n        return False\n",
                "",
                within="drawn",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_speed_verdict.py::MapAnswers.test_an_answer_in_semantics_before_it_is_drawn_is_kept_once_drawn",
        ),
    ),
    Break(
        name="an_answer_is_kept_while_it_still_moves",
        promise="the-wall",
        why="the map pass keeps the first picture that differs from before the step,"
        " mid-animation, so the measured pass never sees that picture again",
        edits=(
            Edit(
                "tool/phone_frames/checks.py",
                "    return previous is not None and differs(previous, now) <= ANSWER_DIFF",
                "    return True",
                within="drawn",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_speed_verdict.py::MapAnswers.test_an_answer_still_moving_is_kept_only_once_it_has_settled",
        ),
    ),
    Break(
        name="a_moved_answer_box_counts_as_settled",
        promise="the-wall",
        why="the crop at one place is compared with the crop at another, so an answer"
        " still sliding in is kept where it was a moment ago",
        edits=(
            Edit(
                "tool/phone_frames/moments.py",
                "then = then if was == box else None",
                "then = then",
                within="Run._answer",
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_speed_verdict.py::MapAnswers.test_an_answer_whose_box_still_moves_is_kept_where_it_stops",
        ),
    ),
    Break(
        name="one_drawing_thread_speaks_for_all",
        promise="the-wall",
        why="in a cut trace a drawing thread that ended early is counted as idle while"
        " another still runs, a number too small said as fact",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                "any(w is None or b > w.last_end() for w in workers)",
                "all(w is None or b > w.last_end() for w in workers)",
                within="drawing",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::DrawingTest.test_one_drawing_thread_ending_early_makes_the_number_unknown",
        ),
    ),
    Break(
        name="a_drawing_threads_parts_are_dropped",
        promise="the-wall",
        why="the drawing thread's parts (app, drawing library, browser calls) are"
        " always empty, so its line never says what the time went to",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                "            groups[g] += ms",
                "            pass",
                within="drawing",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::DrawingTest.test_every_drawing_threads_parts_are_added_up",
        ),
    ),
    Break(
        name="a_true_zero_is_said_not_in_the_trace",
        promise="the-wall",
        why="a drawing thread that really did nothing is reported as unknown",
        edits=(
            Edit(
                "tool/chrome_bench/causes.py",
                '    if part["worker_busy_ms"] is None:',
                '    if not part["worker_busy_ms"]:',
                within="worker_said",
            ),
        ),
        tests=(
            f"{BENCH_TESTS}::DrawingTest.test_a_drawing_thread_that_did_nothing_says_0_not_unknown",
        ),
    ),
    Break(
        name="a_night_nobody_chooses_in_is_played",
        promise="the-wall",
        why="a game where no dealt card chooses ends its night as it opens, so the phone"
        " never shows the night and every multi-game run stops at game 3",
        edits=(
            Edit(
                "tool/phone_frames/tables.py",
                '["Werewolf", "Werewolf", "Seer"],\n'
                '                ["Troublemaker", "Drunk", "Insomniac"],',
                '["Werewolf", "Werewolf", "Insomniac"],\n'
                '                ["Seer", "Troublemaker", "Drunk"],',
            ),
        ),
        tests=(
            f"{GUARDRAILS}/test_play_through_tables.py::EachTable"
            ".test_every_night_has_someone_who_chooses_so_it_waits_to_be_seen",
        ),
    ),
)

JOBS: tuple[Break, ...] = (
    *BENCH,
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
            within="look",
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
        "two_writers_share_a_part_file",
        "`just heavy --status` writes a job's state as its run does; the look's rename"
        " takes the run's part file, the run's own rename fails and the job nobody stopped"
        " says STOPPED, killed outright",
        Edit(
            "tool/job_run.py",
            'f".{path.name}.{os.getpid()}-{threading.get_ident()}.part"',
            'f".{path.name}.part"',
            within="whole",
        ),
        f"{ONE_WRITER}.test_two_writers_of_a_jobs_files_at_once_each_land_whole",
    ),
    _job(
        "a_look_writes_a_live_job",
        "`just heavy --status` saves the job's state beside its run, so a run it lands"
        " on can lose its end or die",
        Edit("tool/jobs.py", "placed(state)", "progress(state, path)", within="status"),
        f"{ONE_WRITER}.test_a_look_at_a_live_job_writes_none_of_its_files",
    ),
    _job(
        "a_look_reads_the_job_before_the_run",
        "an ask as the job ends reads it running, then sees no run and writes STOPPED,"
        " the run is gone, over its PASSED: exit 4 for a job that passed",
        Edit(
            "tool/jobs.py",
            "live = alive(path)\n    state = a_state(load(path), path)",
            "state = a_state(load(path), path)\n    live = alive(path)",
            within="look",
        ),
        f"{ONE_WRITER}.test_a_look_the_run_ends_under_never_writes_over_its_end",
    ),
    _job(
        "the_guardrail_runner_kills_a_stranger_given_a_tests_number",
        "a guardrail run's end kills every process whose session has the number of a test"
        " it ran; a busy machine gives those numbers again in minutes, so it kills another"
        " builder's job or another run's test",
        Edit(
            "tool/guardrail_run.py",
            "live = {p.pid for p, _ in self.running.values() if p.returncode is None}",
            "live = {p.pid for p, _ in self.running.values()}",
            within="Run.stop_all",
        ),
        f"{LEFT}.test_a_stranger_given_an_ended_tests_number_is_never_killed",
    ),
    _job(
        "heavy_reaps_its_command_before_stopping_its_session",
        "heavy stops what a command left by its session's number after reaping it, when"
        " the number may be another builder's job",
        Edit(
            "tool/heavy.py",
            "left = stop_session(group)\n    code = child.wait()",
            "code = child.wait()\n    left = stop_session(group)",
            within="run_command",
        ),
        f"{GUARDRAILS}/test_heavy.py::TheNumberIsItsOwn"
        ".test_heavy_stops_its_commands_session_before_it_reaps_it",
    ),
    _job(
        "a_guardrail_test_waits_in_the_machines_queue",
        "a guardrail test's heavy commands wait in the machine's queue beside every"
        " builder's work and another run's tests",
        Edit(
            "tool/guardrail_run.py",
            'HEAVY_DIR=str(tmp / "heavy")',
            "",
            within="Run.start",
        ),
        f"{LEFT}.test_each_test_file_has_a_heavy_queue_of_its_own",
    ),
    _job(
        "a_failed_slow_step_leaves_the_rest_not_run",
        "one failed tool test in the hand-over's background marks the wide tests and the"
        " contact sheets not run",
        Edit("tool/handover_run.py", "go_on=True", "go_on=False", within="background"),
        f"{HANDOVER}::Background"
        ".test_a_failed_slow_step_leaves_the_others_to_run_and_say_their_results",
    ),
    _job(
        "handover_wait_writes_beside_its_run",
        "`just handover --wait` writes the hand-over file while its run does, and takes or"
        " undoes the run's own write",
        Edit("tool/handover_run.py", "if holder() is None:", "if True:", within="wait"),
        f"{HANDOVER}::Wait.test_wait_answers_within_the_bound_while_the_run_goes_on",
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
    _job(
        "a_handover_sheet_hides_a_changed_picture_of_main_s_length",
        "the sheet skips a pair whose bytes differ but whose length is main's, so a"
        " changed screen is listed as identical to main and nobody looks at it",
        Edit(
            "frontend/tool/handover_sheet.py",
            "before_file.read_bytes() == after_file.read_bytes()",
            "len(before_file.read_bytes()) == len(after_file.read_bytes())",
            within="main",
        ),
        f"{PICTURES}::SheetsDecide"
        ".test_two_pictures_of_the_same_length_that_differ_are_compared",
    ),
    _job(
        "a_main_state_that_failed_to_draw_is_remembered_absent",
        "a state main has but did not draw is kept as one main has not, so every later"
        " hand-over shows it as new with no main beside it",
        Edit(SHOTS, "elif state not in has:", "else:", within="keep_main"),
        f"{PICTURES}::MainKept"
        ".test_a_state_main_has_but_did_not_draw_is_drawn_again_not_remembered_absent",
    ),
    _job(
        "a_handover_prunes_the_key_another_is_using",
        "one hand-over's prune deletes main's pictures another is drawing into, and"
        " every state there shows as new with no main beside it",
        Edit(
            SHOTS,
            "fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)",
            "pass",
            within="prune",
        ),
        f"{PICTURES}::MainKept"
        ".test_a_prune_from_another_hand_over_never_removes_the_key_in_use",
    ),
    _job(
        "a_lock_prune_unlinked_is_kept_without_a_recheck",
        "a run takes its lock on a file a prune has just unlinked, a second prune locks the"
        " new file, and the key in use is removed",
        Edit(SHOTS, "        if same:\n", "        if True:\n", within="hold"),
        f"{PICTURES}::MainKept"
        ".test_a_lock_another_prune_unlinked_is_taken_again_so_the_key_survives",
    ),
    _job(
        "main_s_pictures_pruned_by_name",
        "the store keeps the keys last in the alphabet, not the ones last used",
        Edit(
            SHOTS,
            "key=lambda p: -used[p]",
            "key=lambda p: p.name",
            within="prune",
        ),
        f"{PICTURES}::MainKept"
        ".test_a_key_not_in_use_is_pruned_by_when_it_was_used_not_by_its_name",
    ),
    _job(
        "the_handover_pictures_drawn_one_at_a_time",
        "the parts of the drawing run one after the other, and the pictures take twice"
        " as long with free cores",
        Edit(
            SHOTS,
            "max_workers=max(1, WORKERS)",
            "max_workers=1",
            within="draw_all",
        ),
        f"{PICTURES}::MainKept.test_the_parts_are_drawn_at_the_same_time",
    ),
)
