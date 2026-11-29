# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""Deliberate breaks of the tools that guard the work, and of the guards themselves
(tool/prove_guards.py): one for each guard file, so each is proved to bite."""

from breaks_jobs import JOBS
from breaks_kit import Break, Edit

GUARDRAILS = ".claude/guardrails/tests"
PROVE_GUARDS_TEST = f"{GUARDRAILS}/test_prove_guards.py"
# the harness's own files, held by the tests of test_prove_guards.py, which imports each
HARNESS = tuple(
    f"tool/{name}.py"
    for name in "prove_guards breaks_kit breaks_rules breaks_verdict breaks_server breaks_tools breaks_app breaks_app_still breaks_jobs".split()
)
NIGHT_RESULTS = "backend/apps/onuw/night_results.py"
LEAD_STATE = ".claude/hooks/lead_state.py"

# The guards that came before `just prove-guards` and have no recorded break yet. This list only
# shrinks: a new guard arrives with its break (tool/prove_guards.py fails one listed here that
# was no guard on main), and one that gets a break comes off.
NOT_YET_PROVED = frozenset(
    {
        "frontend/test/design_system/copy/copy_budget_test.dart",
        "frontend/test/design_system/primitives/paper_consistency_test.dart",
        "frontend/test/design_system/primitives/paper_rules_test.dart",
        "frontend/test/design_system/skin/contrast_test.dart",
        "frontend/test/design_system/skin/raw_values_test.dart",
        "frontend/test/design_system/skin/skin_contract_test.dart",
        "frontend/test/helpers/contract/fixture_sources_test.dart",
        "frontend/test/helpers/finger.dart",
        "frontend/test/helpers/screen_sweep.dart",
        "frontend/test/helpers/stage_clock.dart",
        "frontend/test/helpers/still_screen.dart",
        "frontend/test/screen_cases/not_yet_swept.dart",
        "frontend/test_screens/reading_floor.dart",
    }
)


def _tool(name, promise, why, edit, test) -> Break:
    return Break(
        name=name,
        promise=promise,
        why=why,
        edits=(edit,),
        tests=(f"{GUARDRAILS}/{test}",),
    )


TOOLS: tuple[Break, ...] = JOBS + (
    Break(
        name="sample_coverage_loses_the_unmade_choice",
        promise="fixtures-from-samples",
        why="a default night result stops saying nothing was chosen; samples re-recorded",
        edits=(
            Edit(NIGHT_RESULTS, 'drunk_out["nothing_chosen"] = True', "pass"),
            Edit(NIGHT_RESULTS, 'see_team_out["nothing_chosen"] = True', "pass"),
            Edit(NIGHT_RESULTS, 'return {"nothing_chosen": True}', "return {}"),
        ),
        resample=True,
        tests=(
            "backend/tests/contract/test_sample_coverage.py::test_a_choice_left_unmade_is_recorded",
        ),
    ),
    _tool(
        "a_play_finding_with_no_frame_blocks",
        "the-wall",
        "the play-tester's finding with no frame number is accepted, so a vague worry"
        " can fail a pull request",
        Edit(
            "tool/play_verdict.py",
            "        if not FRAME.search(value):",
            "        if False:",
            within="shape",
        ),
        "test_play_verdict.py::TheShape.test_a_finding_with_no_frame_number_is_refused_naming_its_line",
    ),
    _tool(
        "file_size_limit_raised",
        "files-under-600",
        "the size check allows 700 lines",
        Edit("tool/check_file_sizes.py", "LIMIT = 600", "LIMIT = 700"),
        "test_file_sizes.py",
    ),
    _tool(
        "a_tool_imports_a_name_that_moved",
        "guards-hold",
        "tap-hold takes the deck from script.py again, where it no longer is",
        Edit(
            "tool/tap_hold/check.py",
            "from tables import TABLES",
            "from script import DECK, TABLES",
        ),
        "test_tool_imports.py",
    ),
    _tool(
        "a_comment_with_a_rule_is_deleted_unattended",
        "the-wall",
        "no-comments applies a sorter's deletion of a comment that says never or only",
        Edit(
            "tool/empty_comments.py",
            "    if has_rule_word(text):",
            "    if False:",
            within="provably_empty",
        ),
        "test_empty_comments.py::TheClasses.test_a_rule_word_keeps_a_comment_out_of_every_class",
    ),
    _tool(
        "guard_edit_needs_no_reason",
        "guards-hold",
        "any description explains any guard edit",
        Edit(
            "tool/guard_edits.py",
            "    return bool(",
            "    return True or bool(",
            within="explained",
        ),
        "test_guard_edits.py",
    ),
    _tool(
        "a_shortened_no_verify_slips_by",
        "the-wall",
        "the git guard blocks only the full spelling of --no-verify",
        Edit(
            ".claude/hooks/git_guard.py",
            'return len(arg) >= len("--no-veri") and "--no-verify".startswith(arg)',
            'return arg == "--no-verify"',
            within="is_no_verify",
        ),
        "test_git_guard.py",
    ),
    _tool(
        "an_agent_pinning_its_model_counts_as_pinning_both",
        "the-wall",
        "an agent whose definition pins only its model may run with no effort set",
        Edit(
            ".claude/guardrails/rules/subagent_model_effort.py",
            "if not tool_input.get(k) and k not in pins]",
            "if not tool_input.get(k) and not pins]",
            within="check_agent",
        ),
        "test_guardrails.py",
    ),
    _tool(
        "an_agent_gains_a_connector",
        "the-wall",
        "a repo agent's tools: list names a connector, so a subagent holds the owner's MCP tools",
        Edit(
            ".claude/agents/worker.md",
            "tools: Read, Edit, Write, Grep, Glob, Bash",
            "tools: Read, Edit, Write, Grep, Glob, Bash, mcp__Vercel__*",
        ),
        "test_no_connectors.py",
    ),
    _tool(
        "an_agent_loses_its_tool_list",
        "the-wall",
        "a repo agent with no tools: line inherits every tool, the connectors too",
        Edit(
            ".claude/agents/worker.md",
            "tools: Read, Edit, Write, Grep, Glob, Bash\n",
            "",
        ),
        "test_no_connectors.py",
    ),
    _tool(
        "a_built_in_agent_may_be_spawned",
        "the-wall",
        "general-purpose, which carries every connector, passes the Agent hook",
        Edit(
            ".claude/guardrails/rules/repo_agents_only.py",
            "if agent_type in agents",
            'if agent_type in agents or agent_type == "general-purpose"',
            within="check",
        ),
        "test_no_connectors.py",
    ),
    _tool(
        "a_subagent_is_told_by_its_type",
        "the-wall",
        "the connector hook tells a subagent by agent_type, which the lead has under --agent",
        Edit(
            ".claude/guardrails/rules/subagent_connectors.py",
            'not hook.get("agent_id")',
            'not hook.get("agent_type")',
            within="check",
        ),
        "test_no_connectors.py",
    ),
    _tool(
        "an_agent_gets_the_skill_listing",
        "the-wall",
        "an agent lists Skill, which brings every skill of the account into its context",
        Edit(
            ".claude/agents/worker.md",
            "tools: Read, Edit, Write, Grep, Glob, Bash",
            "tools: Read, Edit, Write, Grep, Glob, Bash, Skill",
        ),
        "test_agent_briefs.py",
    ),
    _tool(
        "piece_check_forgets_samples",
        "the-wall",
        "a recorded sample's change reaches no test",
        Edit(
            "tool/piece_check.py",
            'samples = any(c.startswith("contract_samples/") for c in changed)',
            "samples = False",
            within="frontend_tests",
        ),
        "test_piece_check.py",
    ),
    _tool(
        "an_edited_test_pulls_the_reach_in",
        "the-wall",
        "an edited test is a target at distance 0, so the cutoff drops tests 2 imports from the change",
        Edit(
            "tool/piece_check.py",
            'if c.endswith(".dart") and not c.endswith("_test.dart")',
            'if c.endswith(".dart")',
            within="frontend_tests",
        ),
        "test_piece_check.py",
    ),
    _tool(
        "the_handover_runs_only_the_nearest_tests",
        "the-wall",
        "READY is said while a test the change reaches 3 imports away never ran",
        Edit(
            "tool/handover.py",
            "piece.plan(changed, everything=True, screens=True, both_widths=True)",
            "piece.plan(changed, screens=True, both_widths=True)",
            within="steps_for",
        ),
        "test_github_checks.py",
    ),
    _tool(
        "docs_change_ships_the_server",
        "the-wall",
        "a changed .md file moves what Vercel serves",
        Edit(
            "tool/promote_live.py",
            'return not inside.endswith(".md") and not inside.startswith(not_shipped)',
            "return not inside.startswith(not_shipped)",
            within="ships",
        ),
        "test_promote_live.py",
    ),
    _tool(
        "an_undated_reason_covers_a_removed_asset",
        "the-wall",
        "a removed release file is covered by any reason, dated or not",
        Edit(
            "frontend/tool/record_release_assets.py",
            'and not DATED.match(on_purpose.get(path, ""))',
            'and not on_purpose.get(path, "")',
            within="uncovered",
        ),
        "test_release_assets.py",
    ),
    _tool(
        "tidy_clears_a_worktree_someone_works_in",
        "the-wall",
        "a worktree with a process working in it counts as idle, so tidy clears it",
        Edit(
            "tool/tidy.py",
            "            return True\n",
            "            return False\n",
            within="busy",
        ),
        "test_tidy.py",
    ),
    _tool(
        "a_required_check_gets_a_paths_filter",
        "the-wall",
        "Backend Checks runs only when backend/ changes, so it may never start",
        Edit(
            ".github/workflows/backend-tests.yml",
            '  pull_request:\n    branches: ["main", "spec/**"]\n',
            '  pull_request:\n    branches: ["main", "spec/**"]\n    paths: ["backend/**"]\n',
        ),
        "test_workflows.py",
    ),
    _tool(
        "a_shell_script_that_does_not_parse",
        "the-wall",
        "a shell script with a syntax error",
        Edit("tool/previous_build_check.sh", None, '\nif [ -n "$x" ]; then\n'),
        "test_checkout_whole.py::test_every_shell_script_parses",
    ),
    _tool(
        "a_refusal_for_another_reason_passes_the_rehearsal",
        "the-wall",
        "the live-rule rehearsal takes any refused push (a bad token, a network"
        " error) for the rule refusing it, and says PASS",
        Edit(
            "tool/rehearse_live_rule.py",
            "if any(s in said for s in RULE_SAYS):",
            "if True:",
            within="judge",
        ),
        "test_release_workflows.py",
    ),
    _tool(
        "the_way_back_reverts_the_live_migrations",
        "the-wall",
        "undoing a release deletes the migrations the live database has already run",
        Edit(
            "tool/revert_release.py",
            'git("checkout", MAIN, "--", *migrations)',
            "pass",
            within="revert",
        ),
        "test_revert_release.py",
    ),
    _tool(
        "spec_names_a_key_that_is_gone",
        "few-words",
        "a spec may name a copy key that does not exist",
        Edit(
            "tool/copy_page.py",
            "elif key and key not in known[name]:",
            "elif False:",
            within="check_spec",
        ),
        "test_copy_page.py",
    ),
    _tool(
        "a_speed_verdict_ignores_the_runs_own_spread",
        "the-wall",
        "a gap inside the noise the runs themselves show is called better or worse",
        Edit(
            "tool/phone_frames/verdict.py",
            "if abs(gap) <= spread:",
            "if False:",
            within="judge",
        ),
        "test_speed_verdict.py::TheRule.test_press_1_night_pick_is_level_inside_its_own_spread",
    ),
    _tool(
        "a_hold_that_did_not_register_is_timed",
        "the-wall",
        "a card hold let go before it counted gives a number (the silent desync)",
        Edit(
            "tool/phone_frames/moments.py",
            "if hold >= checks.HOLD_CHECKED and not checks.held_showed(anywhere, hold):",
            "if False:",
            within="Run.tap",
        ),
        "test_speed_verdict.py::MeasuredSteps.test_a_hold_that_showed_nothing_while_held_is_lost_not_a_number",
    ),
    _tool(
        "a_step_that_sent_nothing_is_timed",
        "the-wall",
        "a tap whose request never left (it missed, or its screen was not there) gives a number",
        Edit(
            "tool/phone_frames/checks.py",
            "    if not miss:\n        return None",
            "    return None",
            within="lost_actions",
        ),
        "test_speed_verdict.py::MeasuredSteps.test_a_step_without_its_action_is_lost",
    ),
    _tool(
        "the_phones_last_night_choice_races_the_bots",
        "determinism",
        "the night's talk falls inside the phone's last tap in one film and after it in"
        " another (main against main: 49% of the screen, above a broken end board)",
        Edit("tool/phone_frames/script.py", "await bots", "pass", within="game"),
        "test_play_through_tables.py::EachTable"
        ".test_the_phones_last_choice_ends_the_night_and_its_tap_waits_for_the_talk",
    ),
    _tool(
        "a_speed_verdict_runs_beside_other_heavy_jobs",
        "the-wall",
        "a speed verdict takes one slot of the heavy queue, so a test suite runs beside it",
        Edit(
            "tool/phone_frames/speed_verdict.py",
            '"--alone"]',
            "]",
            within="main",
        ),
        "test_speed_verdict.py::TheCommand.test_a_verdict_holds_every_slot_of_the_heavy_queue",
    ),
    _tool(
        "lead_state_injects_for_a_subagent",
        "the-wall",
        "a helper of the lead gets the lead's notes put into its context too",
        Edit(LEAD_STATE, 'if hook.get("agent_id"):', "if False:", within="is_on"),
        "test_lead_state.py",
    ),
    _tool(
        "lead_state_has_no_size_limit",
        "the-wall",
        "a note of any length is put back whole, past what Claude Code keeps",
        Edit(LEAD_STATE, "if len(text) <= limit:", "if True:", within="clip"),
        "test_lead_state.py",
    ),
    _tool(
        "lead_state_acts_without_the_switch",
        "the-wall",
        "the notes come back for every session, lead mode on or not",
        Edit(
            LEAD_STATE,
            "return bool(session) and holder(folder) == session",
            "return True",
            within="is_on",
        ),
        "test_lead_state.py",
    ),
    _tool(
        "lead_state_reminds_on_every_prompt",
        "the-wall",
        "the stale-state line comes back on every prompt, not once in 30 minutes",
        Edit(
            LEAD_STATE,
            "if reminded.exists() and now - reminded.stat().st_mtime < STALE:",
            "if False:",
            within="reminder",
        ),
        "test_lead_state.py",
    ),
    _tool(
        "the_owners_chief_of_staff_words_improved",
        "the-wall",
        "a sentence of the owner's own chief-of-staff text is reworded in the skill",
        Edit(
            ".claude/skills/chief-of-staff/SKILL.md",
            "Protect your context window.",
            "Keep your context small.",
        ),
        "test_lead_skills.py",
    ),
    _tool(
        "an_owner_started_skill_has_no_cap",
        "the-wall",
        "a skill only the owner starts is left out of the per-file cap along with the surface",
        Edit(
            "tool/context_budget.py",
            'for path in skills.ours(DOCS.glob("*.md"))',
            "for path in skills.ours(surface())",
            within="skill_files",
        ),
        "test_context_budget.py",
    ),
    Break(
        name="a_guard_may_arrive_unproved",
        promise="guards-hold",
        why="a guard with no recorded break passes `just prove-guards`",
        edits=(
            Edit(
                "tool/breaks_rules.py",
                "if guard not in bitten and guard not in debt:",
                "if False:",
                within="list_problems",
            ),
        ),
        tests=(PROVE_GUARDS_TEST, f"{GUARDRAILS}/test_prove_guards_runs.py"),
        guards=HARNESS,
    ),
    Break(
        name="a_crash_counts_as_a_catch",
        promise="guards-hold",
        why="a killer test that errors (an import error, a crash) counts as killing a break",
        edits=(
            Edit(
                "tool/breaks_verdict.py",
                'if kind == "error":',
                "if False:",
                within="backend",
            ),
            Edit(
                "tool/breaks_verdict.py",
                "if CRASH.match(message) or not JUDGED.match(message):",
                "if False:",
                within="backend",
            ),
        ),
        tests=(PROVE_GUARDS_TEST, f"{GUARDRAILS}/test_prove_guards_runs.py"),
        guards=HARNESS,
    ),
    Break(
        name="a_models_verdict_counts_as_a_killer",
        promise="guards-hold",
        why="the play-tester's report is counted as another killer, so a guard only a model"
        " saw fail looks redundant in `just prove-guards --redundant`",
        edits=(
            Edit(
                "tool/prove_guards.py",
                "real = {k for k in killers if not k.startswith(MODEL_VERDICTS)}",
                "real = set(killers)",
                within="redundancy",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_prove_guards_runs.py",),
    ),
    Break(
        name="a_sole_killer_is_listed_as_redundant",
        promise="guards-hold",
        why="a guard that alone kills a break is reported redundant: the list would delete it",
        edits=(
            Edit(
                "tool/prove_guards.py",
                "sole = sorted(name for name, others in rows.items() if not others)",
                "sole = []",
                within="redundancy",
            ),
        ),
        tests=(f"{GUARDRAILS}/test_prove_guards_runs.py",),
    ),
    _tool(
        "the_handover_reads_a_file_its_tip_lacks",
        "the-wall",
        "READY on a tip while its steps read a file made during the run that the tip lacks",
        Edit(
            "tool/handover_run.py",
            "--untracked-files=all",
            "--untracked-files=no",
            within="at_tip",
        ),
        "test_handover_run.py::TheTree",
    ),
    _tool(
        "a_ticket_is_compared_with_main_not_its_spec_branch",
        "the-wall",
        "a ticket of a spec branch is compared with main, so the tickets before it"
        " look like its own change",
        Edit(
            "tool/change_base.py",
            "return cut_from(root, head)",
            "return MAIN",
            within="base_ref",
        ),
        "test_change_base.py::SpecBranch",
    ),
    _tool(
        "a_tool_names_main_itself",
        "the-wall",
        "a tool compares with main written out, past the one answer of what a change is built on",
        Edit(
            "tool/guard_edits.py",
            'if "--base" in argv else None',
            'if "--base" in argv else "origin/main"',
            within="main",
        ),
        "test_change_base.py::MainOnlyThroughOneName",
    ),
    _tool(
        "a_pull_requests_target_answers_for_any_repository",
        "the-wall",
        "GitHub's pull-request variables answer for a repository it did not check out,"
        " so every test that builds its own goes red on a pull request into a spec branch",
        Edit(
            "tool/change_base.py",
            'return f"origin/{name}" if github_made_it else None',
            'return f"origin/{name}"',
            within="_target",
        ),
        "test_change_base.py::ChangeBase",
    ),
    _tool(
        "a_branch_the_spec_holds_is_taken_for_its_ticket",
        "the-wall",
        "a branch whose commits a spec branch holds (the release, the spec under another"
        " name) is compared with that spec, and shows nothing changed",
        Edit(
            "tool/change_base.py",
            "at = _merge_base(root, spec, head) if own.stdout.strip() else None",
            "at = _merge_base(root, spec, head)",
            within="cut_from",
        ),
        "test_change_base.py::SpecBranch",
    ),
    _tool(
        "a_branch_the_spec_took_in_is_taken_for_its_ticket",
        "the-wall",
        "a branch for main that a spec branch merged is compared with that spec, so its"
        " guard edit needs no line",
        Edit(
            "tool/change_base.py",
            "if at not in line:\n            continue",
            "if not line:\n            continue",
            within="cut_from",
        ),
        "test_change_base.py::SpecBranch",
    ),
    _tool(
        "the_previous_build_of_a_spec_ticket_is_mains_tip",
        "the-wall",
        "in GitHub's shallow checkout of a spec ticket the previous build is main's tip,"
        " so a migration main gained since looks like the ticket's",
        Edit(
            "tool/change_base.py",
            "return _merge_base(root, ref, head) or _deepened(root, ref, head)",
            "return _merge_base(root, ref, head) or ref",
            within="change_base",
        ),
        "test_change_base.py::PreviousBuildOfASpecTicket",
    ),
)
