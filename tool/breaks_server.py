# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The server's deliberate breaks (tool/prove_guards.py). The first sixteen are the correctness
audit's of 28 November 2026 (B1 to B12 here, F1 and F3 in breaks_app.py), kept under their
audit names."""

from breaks_kit import Break, Edit

VOTING = "backend/apps/onuw/voting.py"
CONSUMER = "backend/apps/onuw/consumers.py"
NIGHT_WINDOW = "backend/apps/onuw/night_window.py"
TWO_DEALS = "backend/tests/privacy/test_two_deals.py"
# the helpers the two-deal test imports: the script and comparison, the viewer's sockets
TWO_DEALS_HELPERS = (
    "backend/tests/privacy/two_deals.py",
    "backend/tests/privacy/sockets.py",
)
SERIALIZERS = "backend/apps/onuw/serializers.py"
ME_ANCHOR = '        data["vote_targets"] = self._vote_targets(instance)\n'
# The two-deal test's comparison, and only it, says this word: a scripted move refused
# or a case that did not differ is a ScriptError, which proves nothing.
LEARNS = "learns"
WOLF_IDS = (
    'sorted(Game.objects.get(id=game_id).player_roles.filter(original_role="Werewolf")'
    '.values_list("user_id", flat=True))'
)
RESULT = (
    "        results.append(\n"
    '            {"wave": window, "action_type": action_type, "revealed_info": revealed}'
)


def _two_deals(name: str, why: str, *edits: Edit) -> Break:
    """A leak the two-deal test must see (the review of 28 November 2026 found each)."""
    return Break(
        name=name,
        promise="hidden-information",
        why=why,
        edits=edits,
        tests=(TWO_DEALS,),
        guards=TWO_DEALS_HELPERS,
        expect=LEARNS,
    )


def _on_me(name: str, why: str, line: str) -> Break:
    return _two_deals(name, why, Edit(SERIALIZERS, ME_ANCHOR, ME_ANCHOR + line))


LEAKS: tuple[Break, ...] = (
    _on_me(
        "L1_wolf_count_on_me",
        "/me/ counts the werewolves seated",
        '        data["x"] = sum(pr.original_role == "Werewolf"'
        ' for pr in self.context.get("all_player_roles", []))\n',
    ),
    _on_me(
        "L2_wolf_in_the_centre_on_me",
        "/me/ says whether a werewolf is in the centre",
        '        data["x"] = "Werewolf" in (instance.dealt_center_cards'
        " or instance.center_cards)\n",
    ),
    _on_me(
        "L3_your_card_now_while_voting",
        "/me/ shows the card you hold now, while voting",
        '        data["x"] = self.context["player_role"].current_role'
        ' if instance.phase == "voting" else None\n',
    ),
    _on_me(
        "L4_votes_on_you_before_the_reveal",
        "/me/ counts the votes on you before the reveal",
        '        data["x"] = sum(pr.vote_target_id == self.context["player_role"].user_id'
        ' for pr in self.context.get("all_player_roles", []))\n',
    ),
    _two_deals(
        "L5_players_ordered_by_role",
        "the players list is ordered by role",
        Edit(
            "backend/apps/onuw/views_read.py",
            'all_prs = game.player_roles.select_related("user").all()',
            'all_prs = game.player_roles.select_related("user").order_by("original_role", "user_id")',
        ),
    ),
    _two_deals(
        "L6_seen_answers_wolf_ids",
        "marking the night results seen answers the werewolves' ids",
        Edit(
            "backend/apps/onuw/views_play.py",
            '        return Response({"night_results_seen": stored})',
            '        return Response({"night_results_seen": stored, "w": sorted(game.player_roles'
            '.filter(original_role="Werewolf").values_list("user_id", flat=True))})',
        ),
    ),
    # The review's own edit set Server-Timing in the view; the timing middleware writes
    # that header last, so it leaked nothing. The same seat in a header that stays:
    _two_deals(
        "L7_a_seat_in_a_header_of_me",
        "/me/ answers with a header carrying the first werewolf's seat",
        Edit(
            "backend/apps/onuw/views.py",
            "        return Response(me_body(game, player_role, all_player_roles))\n",
            "        r = Response(me_body(game, player_role, all_player_roles))\n"
            '        r["X-Table"] = str(next((i for i, pr in enumerate(all_player_roles)'
            ' if pr.original_role == "Werewolf"), 0))\n'
            "        return r\n",
            within="GameMeView.get",
        ),
    ),
    _two_deals(
        "L8_timing_detail_on_live",
        "the live settings switch the Server-Timing detail on (its counts tell hidden play)",
        Edit(
            "backend/config/settings/vercel.py",
            "SERVER_TIMING_DETAIL = False",
            "SERVER_TIMING_DETAIL = True",
        ),
    ),
    # The review's second round: three leaks the two-deal test did not see.
    _two_deals(
        "L9_wolf_ids_in_the_beat",
        "the game socket's beat, sent straight on the socket (no group), carries the"
        " werewolves' ids",
        Edit(
            "backend/apps/onuw/beat.py",
            '    return _token(game["phase"], game["current_wave"], moved_on)',
            '    return {**_token(game["phase"], game["current_wave"], moved_on),'
            f' "w": {WOLF_IDS}}}',
            within="token",
        ),
    ),
    _two_deals(
        "L10_troublemaker_told_the_cards_it_swapped",
        "the Troublemaker's night result names the two cards it swapped (it reads nothing)",
        Edit(
            "backend/apps/onuw/night_results.py",
            RESULT,
            '        if entry.get("action_type") == "swap_others":\n'
            '            ids = entry.get("targets", {}).get("player_ids", [])\n'
            '            revealed = {**revealed, "roles": [PlayerRole.objects.get('
            "game=game, user_id=i).original_role for i in ids]}\n" + RESULT,
            within="night_results_for_player",
        ),
    ),
    _two_deals(
        "L11_drunk_told_the_card_it_took",
        "the Drunk's night result names the centre card it took (it reads nothing)",
        Edit(
            "backend/apps/onuw/night_results.py",
            RESULT,
            '        if entry.get("action_type") == "swap_with_center":\n'
            '            i = int(entry.get("targets", {}).get("center_index", 0))\n'
            '            revealed = {**revealed, "took": (game.dealt_center_cards'
            " or game.center_cards)[i]}\n" + RESULT,
            within="night_results_for_player",
        ),
    ),
    # The review's second round: three more it found caught, kept so they stay caught.
    _two_deals(
        "L12_wolf_ids_in_the_pushed_own_view",
        "each phone's own view, pushed as a stage opens, carries the werewolves' ids",
        Edit(
            "backend/apps/onuw/own_view.py",
            "        views = [_own_message(game.id, view) for view in views_for(game, prs)]",
            '        views = [(g, {**m, "me": {**m["me"], "w": sorted(pr.user_id for pr in'
            ' prs if pr.original_role == "Werewolf")}}) for g, m in (_own_message('
            "game.id, view) for view in views_for(game, prs))]",
            within="stage_batch",
        ),
    ),
    _two_deals(
        "L13_a_pack_flag_on_the_players_list",
        "the players list says whether two werewolves are seated",
        Edit(
            "backend/apps/onuw/views_read.py",
            '        return Response({"players": players})',
            '        return Response({"players": players, "pack": sum(pr.original_role =='
            ' "Werewolf" for pr in all_prs) >= 2})',
        ),
    ),
    _two_deals(
        "L14_a_longer_night_when_a_wolf_is_in_the_centre",
        "a night window lasts five seconds longer when a werewolf is in the centre",
        Edit(
            NIGHT_WINDOW,
            "opened_at + timedelta(seconds=seconds) if seconds > 0 else None",
            'opened_at + timedelta(seconds=seconds + (5 if "Werewolf" in'
            " (game.dealt_center_cards or game.center_cards) else 0))"
            " if seconds > 0 else None",
        ),
    ),
    _two_deals(
        "L15_where_am_i_names_the_werewolves_by_id",
        "where am I (/me/table/) answers the werewolves' ids: no role word in it",
        Edit(
            "backend/apps/onuw/hooks.py",
            '        return {"game_id": str(game.id), "phase": game.phase}',
            '        return {"game_id": str(game.id), "phase": game.phase, "w": sorted('
            'game.player_roles.filter(original_role="Werewolf")'
            '.values_list("user_id", flat=True))}',
        ),
    ),
)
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
)

SERVER: tuple[Break, ...] = SERVER_AUDIT + LEAKS + BOGUS + TEST_TOOLS
