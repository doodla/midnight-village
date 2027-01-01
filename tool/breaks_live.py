"""The recorded breaks of the tools that stand between a mistake and the live server's data
(tool/prove_guards.py): the way back, the live rule's rehearsal, the previous build."""

from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"

LIVE: tuple[Break, ...] = (
    Break(
        name="the_way_back_reverts_the_live_migrations",
        why="undoing a release deletes the migrations the live database has already run",
        edits=(
            Edit(
                "tool/revert_release.py",
                'git("checkout", MAIN, "--", *migrations)',
                "pass",
                within="revert",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_revert_release.py",),
    ),
    Break(
        name="a_refusal_for_another_reason_passes_the_rehearsal",
        why="the live-rule rehearsal takes any refused push (a bad token, a network"
        " error) for the rule refusing it, and says PASS",
        edits=(
            Edit(
                "tool/rehearse_live_rule.py",
                "if any(s in said for s in RULE_SAYS):",
                "if True:",
                within="judge",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_release_workflows.py",),
    ),
    Break(
        name="the_previous_build_of_a_spec_ticket_is_mains_tip",
        why="in GitHub's shallow checkout of a spec ticket the previous build is main's tip,"
        " so a migration main gained since looks like the ticket's",
        edits=(
            Edit(
                "tool/change_base.py",
                "return _merge_base(root, ref, head) or _deepened(root, ref, head)",
                "return _merge_base(root, ref, head) or ref",
                within="change_base",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_change_base.py::PreviousBuildOfASpecTicket",),
    ),
    Break(
        name="a_change_to_the_checks_vouches_for_itself",
        why="a change that weakens a check goes live on that weakened check's word",
        edits=(
            Edit("tool/live_proof.py", "if itself:", "if False:", within="Proof.prove"),
        ),
        tests=(f"{GUARDRAILS}/test_live_proof.py",),
    ),
    Break(
        name="a_skipped_check_counts_as_passed",
        why="a merge goes live although a required check never ran on it",
        edits=(
            Edit(
                "tool/live_proof.py",
                'if ended != ["success"]:',
                'if "failure" in ended:',
                within="Proof.green",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_live_proof.py",),
    ),
    Break(
        name="a_new_change_lands_on_a_broken_game",
        why="after a failed live check the next change goes live without main's checks",
        edits=(
            Edit(
                "tool/live_proof.py",
                "self.the_live_game_works(commit, live, floor)",
                "pass",
                within="Proof.prove",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_live_proof.py",),
    ),
)
