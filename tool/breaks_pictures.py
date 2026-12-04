# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the hand-over's pictures: main's side kept and shared
(tool/handover_pictures.py), drawn several at once, and the contact sheets
(frontend/tool/handover_sheet.py): part of breaks_jobs.JOBS (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
PICTURES = f"{GUARDRAILS}/test_handover_pictures.py"
SHOTS = "tool/handover_pictures.py"
SHEET = "frontend/tool/handover_sheet.py"


def _job(name, why, edits, test) -> Break:
    edits = edits if isinstance(edits, tuple) else (edits,)
    return Break(name=name, promise="the-wall", why=why, edits=edits, tests=(test,))


HANDOVER_PICTURES: tuple[Break, ...] = (
    _job(
        "a_handover_sheet_hides_a_changed_picture_of_main_s_length",
        "the sheet skips a pair whose bytes differ but whose length is main's, so a"
        " changed screen is listed as identical to main and nobody looks at it",
        Edit(
            SHEET,
            "before_file.read_bytes() == after_file.read_bytes()",
            "len(before_file.read_bytes()) == len(after_file.read_bytes())",
            within="main",
        ),
        f"{PICTURES}::SheetsDecide"
        ".test_two_pictures_of_the_same_length_that_differ_are_compared",
    ),
    _job(
        "the_handover_sheets_keep_every_full_size_row",
        "the contact sheets keep every full-size row (about 44 MB at 412x915) until the"
        " end, and a change that reaches every state runs the machine out of memory",
        (
            Edit(
                SHEET,
                "    page_rows: list[Image.Image] = []\n",
                "    page_rows: list[Image.Image] = []\n    every_row = []\n",
                within="main",
            ),
            Edit(SHEET, "del row, panels", "every_row.append(row)", within="main"),
        ),
        f"{GUARDRAILS}/test_handover_sheet.py::FewPicturesAtOnce"
        ".test_the_sheets_of_many_full_size_pairs_stay_under_the_ceiling",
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
    _job(
        "both_sides_drawn_by_one_flutter",
        "draw() runs whatever `flutter` means here, not the drawn checkout's pin: a"
        " Flutter upgrade's sheets compare the new Flutter with itself and show nothing",
        Edit(
            SHOTS,
            "            drawn_from.flutter_for(drawn_from.pin_in(checkout)),\n",
            '            "flutter",\n',
            within="draw",
        ),
        f"{PICTURES}::Reached.test_each_checkout_is_drawn_by_the_flutter_it_pins",
    ),
)
