"""The server's recorded breaks (tool/prove_guards.py): what a phone may learn, the vote's
row lock, and that the privacy tests themselves still run. The leaks are breaks_leaks.py."""

from breaks_kit import Break, Edit
from breaks_leaks import LEAKS, LEARNS, NIGHT_WINDOW, TWO_DEALS

VOTING = "backend/apps/onuw/voting.py"
CONSUMER = "backend/apps/onuw/consumers.py"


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


SERVER: tuple[Break, ...] = (
    Break(
        name="B1_werewolf_ids_on_the_table_socket",
        why="the werewolves' player numbers ride on a message every phone receives",
        edits=_phase_change_with(
            'sorted(game.player_roles.filter(original_role="Werewolf")'
            '.values_list("user_id", flat=True))'
        ),
        resample=True,
        # the privacy guard looks for role words only and passes on this
        tests=(TWO_DEALS,),
        expect=LEARNS,
    ),
    Break(
        name="B2_role_words_on_the_table_socket",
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
                "voters = PlayerRole.objects.select_for_update()",
                "voters = PlayerRole.objects.all()",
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
        name="T3_a_case_main_ran_dropped_from_the_two_deal_list",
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
        why="the viewers' games, which a plain run leaves out, keep their own job but"
        " 'Backend Checks' stops needing it, so no required check runs them",
        edits=(
            Edit(
                ".github/workflows/backend-tests.yml",
                "    needs: [proof, static, backend, privacy-wide]\n",
                "    needs: [proof, static, backend]\n",
                within="  backend-checks:",
            ),
        ),
        tests=(
            "backend/tests/test_left_out_runs_on_github.py::test_every_test_a_plain_run"
            "_leaves_out_is_run_by_a_required_github_check",
        ),
        expect="run by no required GitHub check",
    ),
    *LEAKS,
)
