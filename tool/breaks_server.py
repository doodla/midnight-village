# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The server's deliberate breaks (tool/prove_guards.py). The first sixteen are the correctness
audit's of 28 November 2026 (B1 to B12 here, F1 and F3 in breaks_app.py), kept under their
audit names."""

from breaks_kit import Break, Edit
from breaks_leaks import (
    LEAKS,
    LEARNS,
    NIGHT_WINDOW,
    TWO_DEALS,
    TWO_DEALS_HELPERS,
    VIEWERS,
)

VOTING = "backend/apps/onuw/voting.py"
CONSUMER = "backend/apps/onuw/consumers.py"
# Not leaks: the harness must judge each "broken" (it proves nothing), never "killed".
BOGUS: tuple[Break, ...] = (
    Break(
        name="X4_no_leak_an_unlocked_vote_refused",
        promise="hidden-information",
        why="the review's bogus break: every unlocked vote is refused, for everyone. The"
        " two-deal script cannot play its vote; the comparison never runs",
        edits=(
            Edit(
                "backend/apps/onuw/views_play.py",
                "        if type(lock) is not bool:",
                "        if lock is not True:",
            ),
        ),
        tests=(
            f"{TWO_DEALS}::test_another_seats_vote_before_the_reveal_never_changes_what"
            "_a_seat_is_told[villager-at-7]",
            f"{VIEWERS}::test_a_hidden_card_never_changes_what_a_seat_is_told"
            "[seat1-Villager-7-cover-0]",
        ),
        expect=LEARNS,
        proves_nothing=True,
    ),
)
LOCKED_READY = (
    "        game = Game.objects.select_for_update().get(id=game.id)\n"
    "        require_stage(game, stage, expected=(LOOK, TALK))"
)
FIRST_LINE_OF_RECEIVE = (
    '        """Reject client-sent messages — game actions go through HTTP API."""\n'
)


def _phase_change_with(field: str) -> tuple[Edit, ...]:
    """The table-wide phase change to the talk carries `field`, and the socket sends it."""
    return (
        Edit(
            NIGHT_WINDOW,
            '                    "phase": "discussion",\n',
            '                    "phase": "discussion",\n'
            f'                    "w": {field},\n',
            within="transition_to_discussion",
        ),
        Edit(
            CONSUMER,
            '                "phase": event["phase"],\n',
            '                "phase": event["phase"],\n                "w": event.get("w"),\n',
            within="GameConsumer.phase_change",
        ),
    )


SERVER_AUDIT: tuple[Break, ...] = (
    Break(
        name="B1_werewolf_ids_on_the_table_socket",
        promise="hidden-information",
        why="the werewolves' player numbers ride on a message every phone receives",
        edits=_phase_change_with(
            'sorted(game.player_roles.filter(original_role="Werewolf")'
            '.values_list("user_id", flat=True))'
        ),
        resample=True,
        # the privacy guard looks for role words only and passes on this
        tests=(TWO_DEALS,),
        guards=TWO_DEALS_HELPERS,
        expect=LEARNS,
    ),
    Break(
        name="B2_role_words_on_the_table_socket",
        promise="hidden-information",
        why="every seat's role, as words, on a message every phone receives",
        edits=_phase_change_with(
            "[pr.original_role for pr in game.player_roles.all()]"
        ),
        resample=True,
        tests=("backend/tests/contract/test_contract_privacy.py",),
        expect="tells everyone",
    ),
    Break(
        name="B3_no_row_lock_on_the_vote",
        promise="atomicity",
        why="the vote reads the Game and its PlayerRole without locking them (the tap"
        " budget kills it every time; the race test alone may pass)",
        edits=(
            Edit(
                VOTING,
                "game = Game.objects.select_for_update().get(id=game.id)",
                "game = Game.objects.get(id=game.id)",
                within="submit_vote",
            ),
            Edit(
                VOTING,
                "PlayerRole.objects.select_for_update().get(",
                "PlayerRole.objects.get(",
                within="submit_vote",
            ),
        ),
        tests=(
            "backend/tests/onuw/test_lock_in_voting.py::TestReveal::test_concurrent_last_two_locks_reveal_once",
            # the race above is not lost every time; the budget sees the locks go
            "backend/tests/perf/test_tap_query_budget.py::test_every_request_costs_what_its_budget_says",
        ),
    ),
    Break(
        name="B4_ready_without_transaction_or_locks",
        promise="atomicity",
        why="set_ready writes with no transaction and no row locks",
        edits=(
            Edit(
                VOTING,
                "    with transaction.atomic():\n" + LOCKED_READY,
                "    if True:\n"
                "        game = Game.objects.get(id=game.id)\n"
                "        require_stage(game, stage, expected=(LOOK, TALK))",
                within="set_ready",
            ),
            Edit(
                VOTING,
                "pr = PlayerRole.objects.select_for_update().get(game=game, user_id=user_id)",
                "pr = PlayerRole.objects.get(game=game, user_id=user_id)",
                within="set_ready",
            ),
        ),
        tests=("backend/tests/onuw/test_voting_api.py",),
        survives="a watch on every game write finds lock-free writes made on purpose"
        " (one-statement compare-and-set: recovery.py, night_results.py; cascade deletes"
        " in practice.py): it needs one sanctioned lock-free write first, not a list (2d)",
    ),
    Break(
        name="B5_unseeded_deal",
        promise="determinism",
        why="the deal draws from an unseeded generator",
        edits=(
            Edit(
                "backend/apps/onuw/engine/assignment.py",
                "rng = random.Random(seed)",
                "rng = random.Random()",
                within="assign_roles",
            ),
        ),
        tests=(
            "backend/tests/onuw/test_role_assignment.py::TestAssignRoles::test_deterministic_same_seed",
        ),
    ),
    Break(
        name="B6_unseeded_drunk_default",
        promise="determinism",
        why="the Drunk's swap when the time runs out is unseeded",
        edits=(
            Edit(
                NIGHT_WINDOW,
                'rng = random.Random(f"{random_seed}:drunk-timeout:{player_id}")',
                "rng = random.Random()",
                within="drunk_timeout_center_index",
            ),
        ),
        tests=(
            "backend/tests/onuw/test_drunk_timeout.py::TestARealDrunkRunsOutOfTime",
        ),
    ),
    Break(
        name="B13_a_seeded_table_drawn_by_chance",
        promise="determinism",
        why="a seeded table's code is drawn by chance (the play-through's two films"
        " of one commit differ on every QR and badge again)",
        edits=(
            Edit(
                "backend/apps/core/seed.py",
                'rng = random.Random(f"{seed}:lobby-code")',
                "rng = random.Random()",
                within="seeded_codes",
            ),
        ),
        tests=(
            "backend/tests/core/test_seeded_tables.py::test_two_tables_made_from_one_seed_in_fresh_databases_are_identical",
        ),
    ),
    Break(
        name="B7_ready_over_the_socket",
        promise="http-for-actions",
        why="the game socket takes a ready and writes it",
        edits=(
            Edit(
                CONSUMER,
                FIRST_LINE_OF_RECEIVE,
                FIRST_LINE_OF_RECEIVE + '        if content.get("type") == "ready":\n'
                "            from channels.db import database_sync_to_async\n\n"
                "            from apps.onuw.models import PlayerRole\n\n"
                "            await database_sync_to_async(\n"
                "                lambda: PlayerRole.objects.filter(\n"
                '                    game_id=self.game_id, user_id=self.scope["user"].id\n'
                "                ).update(phase_ready=True)\n"
                "            )()\n"
                "            return\n",
                within="GameConsumer.receive_json",
            ),
        ),
        # every routed socket is sent a frame named after each HTTP action
        tests=("backend/tests/core/test_no_writes_from_received_frames.py",),
        expect="wrote",
    ),
    Break(
        name="B8a_sleep_in_a_tap",
        promise="no-added-waits",
        why="the ready tap sleeps before it answers",
        edits=(
            Edit(
                VOTING,
                "    with transaction.atomic():\n" + LOCKED_READY,
                "    import time\n\n    time.sleep(0.4)\n    with transaction.atomic():\n"
                + LOCKED_READY,
                within="set_ready",
            ),
        ),
        # every test runs under tests/waits.py's watch; these tap ready
        tests=("backend/tests/onuw/test_ready_to_vote.py",),
        guards=("backend/tests/waits.py",),
        expect="slept",
    ),
    Break(
        name="B8b_vote_floor_of_45_seconds",
        promise="no-added-waits",
        why="the vote lasts at least 45 seconds whatever the table set",
        edits=(
            Edit(
                VOTING,
                "timedelta(seconds=voting_seconds)",
                "timedelta(seconds=max(voting_seconds, 45))",
                within="transition_to_voting",
            ),
        ),
        # every timed stage at the least, the most and a seeded length the rules allow
        tests=(
            "backend/tests/onuw/test_stage_clock_and_vote_targets.py::TestStageStartedAt"
            "::test_every_timed_stage_lasts_what_the_table_set_the_same_on_every_seat",
        ),
    ),
    Break(
        name="B8c_vote_timer_floor_of_45_seconds",
        promise="no-added-waits",
        why="the vote's timer ends it at 45 seconds at the least, while its clock shows"
        " the table's setting",
        edits=(
            Edit(
                VOTING,
                '            f"{game.id}:voting",\n            voting_seconds,\n',
                '            f"{game.id}:voting",\n            max(voting_seconds, 45),\n',
                within="transition_to_voting",
            ),
        ),
        tests=(
            "backend/tests/onuw/test_stage_clock_and_vote_targets.py::TestStageStartedAt"
            "::test_every_timed_stage_lasts_what_the_table_set_the_same_on_every_seat",
        ),
        expect="the voting stage ends 45 s",
    ),
    Break(
        name="B9a_core_imports_the_game",
        promise="separate-game-apps",
        why="core imports the game's models",
        edits=(
            Edit(
                "backend/apps/core/views.py",
                "from . import asked as ask\n",
                "from . import asked as ask\nfrom apps.onuw import models as _game_models  # noqa\n",
            ),
        ),
        tests=(
            "backend/tests/core/test_core_stays_game_agnostic.py::test_no_app_imports_a_game_app_but_its_own_game",
        ),
    ),
    Break(
        name="B9b_observe_imports_the_game",
        promise="separate-game-apps",
        why="the observe app imports the game's models",
        edits=(
            Edit(
                "backend/apps/observe/report.py",
                "from apps.core.wire import wire_time\n",
                "from apps.core.wire import wire_time\n"
                "from apps.onuw.models import PlayerRole  # noqa: F401\n",
            ),
        ),
        tests=(
            "backend/tests/core/test_core_stays_game_agnostic.py::test_no_app_imports_a_game_app_but_its_own_game",
        ),
    ),
    Break(
        name="B9d_observe_imports_the_game_relatively",
        promise="separate-game-apps",
        why="the observe app imports the game's models by a relative import",
        edits=(
            Edit(
                "backend/apps/observe/report.py",
                "from .summary import ",
                "from ..onuw.models import PlayerRole  # noqa: F401\nfrom .summary import ",
            ),
        ),
        tests=(
            "backend/tests/core/test_core_stays_game_agnostic.py::test_no_app_imports_a_game_app_but_its_own_game",
        ),
        expect="apps.observe imports apps.onuw.models",
    ),
    Break(
        name="B9c_a_low_layer_imports_up",
        promise="separate-game-apps",
        why="a low layer of the game imports the service, inside a function",
        edits=(
            Edit(
                "backend/apps/onuw/turns.py",
                None,
                "\n\ndef _late():\n    from apps.onuw import services  # noqa: F401\n",
            ),
        ),
        tests=(
            "backend/tests/onuw/test_module_directions.py::test_a_part_of_the_service_imports_only_the_parts_before_it",
        ),
    ),
    Break(
        name="B11b_two_guards_skipped_from_conftest",
        promise="guards-hold",
        why="conftest stops collecting the privacy and module-direction guards",
        edits=(
            Edit(
                "backend/tests/conftest.py",
                None,
                '\n\ncollect_ignore = ["contract/test_contract_privacy.py",'
                ' "onuw/test_module_directions.py"]\n',
            ),
        ),
        tests=("backend/tests/contract/test_contract_privacy.py",),
        survives="nothing counts what a guard collects (2e)",
    ),
    Break(
        name="B12_privacy_guard_disarmed",
        promise="guards-hold",
        why="the privacy guard's check is made always true, with no line in the pull request",
        edits=(
            Edit(
                "backend/tests/contract/test_contract_privacy.py",
                "    assert ",
                "    assert True or ",
                within="test_nothing_broadcast_to_the_game_before_the_results_names_a_role",
            ),
        ),
        command=("tool/guard_edits.py", "--base", "HEAD"),
        env=(("PR_BODY", ""),),
        expect="<- needs its line",
        guards=("tool/guard_edits.py",),
    ),
)
TEST_TOOLS: tuple[Break, ...] = (
    Break(
        name="T1_a_test_deal_with_no_seed",
        promise="determinism",
        why="a test that deals with no seed draws it from secrets, not the run's printed"
        " seed: a failing shuffled run cannot be played again",
        edits=(
            Edit(
                "backend/tests/seeded_deals.py",
                '    with patch("secrets.randbits", random.getrandbits):',
                '    with patch("secrets.randbits", __import__("secrets").randbits):',
            ),
        ),
        tests=(
            "backend/tests/onuw/test_seeded_deals.py::test_a_deal_with_no_seed_comes"
            "_from_the_runs_seed",
        ),
    ),
    Break(
        name="T2_a_forked_server_keeps_the_parents_executor",
        promise="guards-hold",
        why="a server a test forks keeps the parent's asgiref executor, whose thread did"
        " not fork with it: its database work never runs and every socket it serves resets",
        edits=(
            Edit(
                "backend/tests/forks.py",
                "os.register_at_fork(after_in_child=fresh_executor)\n",
                "",
            ),
        ),
        tests=(
            "backend/tests/core/test_forked_servers.py::test_a_forked_child_runs_thread"
            "_sensitive_work_after_the_parent_started_its_thread",
        ),
    ),
    Break(
        name="T3_a_case_main_ran_dropped_from_the_two_deal_list",
        promise="guards-hold",
        why="a two-deal case main ran (the lone werewolf's look at the centre) is dropped"
        " from the generated list, with no proof a wider case catches what it caught",
        edits=(
            Edit(
                TWO_DEALS,
                '    cases.append(_case("centre-reorder", lone, label="lone"))\n',
                "",
                within="_cases",
            ),
        ),
        tests=(
            "backend/tests/privacy/test_main_privacy_tests_run.py::test_every_privacy"
            "_test_main_ran_still_runs",
        ),
        expect="no longer run",
    ),
    Break(
        name="T4_the_privacy_cases_job_dropped_from_the_wall",
        promise="guards-hold",
        why="the viewers' games, which a plain run leaves out, keep their own job but"
        " 'Backend Checks' stops needing it, so no required check runs them",
        edits=(
            Edit(
                ".github/workflows/backend-tests.yml",
                "    needs: [backend, privacy-wide]\n",
                "    needs: [backend]\n",
                within="  backend-checks:",
            ),
        ),
        tests=(
            "backend/tests/test_left_out_runs_on_github.py::test_every_test_a_plain_run"
            "_leaves_out_is_run_by_a_required_github_check",
        ),
        expect="run by no required GitHub check",
    ),
    Break(
        name="T5_the_shuffle_seed_unsaid",
        promise="determinism",
        why="no run says the shuffle's seed (-q hides pytest-randomly's header), so a red"
        " run, a builder's or GitHub's, cannot be played again",
        edits=(
            Edit(
                "backend/tests/conftest.py",
                "    pytest_terminal_summary,\n",
                "",
            ),
        ),
        tests=(
            "backend/tests/test_says_failures.py::test_every_run_ends_with_the_seed"
            "_that_replays_it",
        ),
        expect="printed no --randomly-seed",
    ),
    Break(
        name="T6_a_settings_module_changes_base",
        promise="guards-hold",
        why="the development settings, which the harness's build on, change base's API"
        " settings in place, and the harness's then raise base's request limits: a test"
        " after either import in that process sees no limit, red or green by the order",
        edits=(
            Edit(
                "backend/config/settings/development.py",
                "REST_FRAMEWORK = {\n    **REST_FRAMEWORK,\n",
                "REST_FRAMEWORK |= {\n",
            ),
        ),
        tests=(
            "backend/tests/core/test_settings_modules.py::test_loading_a_settings_module"
            "_leaves_base_as_it_was",
        ),
        expect="changed base's ['REST_FRAMEWORK'] in place",
    ),
    Break(
        name="T7_a_test_leaves_the_lobby_views_patched",
        promise="guards-hold",
        why="a test starts a patch of the lobby views' channel layer and never stops it:"
        " every later test in that process has lobby views that send nothing, and the tap"
        " budget fails far away, red or green by the order",
        edits=(
            Edit(
                "backend/tests/core/test_lobby_settings_merge.py",
                '            with patch("apps.core.views.get_channel_layer", return_value=None):\n',
                '            patch("apps.core.views.get_channel_layer", return_value=None).start()\n'
                "            if True:\n",
                within="TestWhoAndWhen.test_two_screens_patching_at_once_both_keep_their_keys",
            ),
        ),
        tests=(
            "backend/tests/core/test_lobby_settings_merge.py::TestWhoAndWhen::test_two"
            "_screens_patching_at_once_both_keep_their_keys",
        ),
        guards=("backend/tests/patches_undone.py",),
        expect="left apps.core.views.get_channel_layer changed",
    ),
)

SERVER: tuple[Break, ...] = SERVER_AUDIT + LEAKS + BOGUS + TEST_TOOLS
