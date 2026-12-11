"""The cases `tool/replay.py` runs: past incidents as pass/fail, and the questions for
the ones that cannot be run. Read docs/dev/replay.md first.

`fix` is the commit that fixed a real bug; its code change is reversed on today's main.
`edits` are (path, old, new) string replacements for a fault with no fix commit.
`Run.expect` is text the catching run must print, so a failure for another reason is
"broken", not "caught".
"""

from dataclasses import dataclass, field


@dataclass
class Run:
    check: str
    cmd: list
    cwd: str
    expect: str
    mark: str = ""
    env: dict = field(default_factory=dict)


@dataclass
class Case:
    id: str
    kind: str
    pr: int
    title: str
    fix: str = ""
    paths: list = field(default_factory=list)
    edits: list = field(default_factory=list)
    runs: list = field(default_factory=list)
    question: str = ""
    seen: str = ""


def backend(test: str, expect: str) -> Run:
    return Run(
        "backend-tests", ["just", "test-backend", test], "backend", expect, "FAILED"
    )


def widget(test: str, expect: str) -> Run:
    cmd = ["flutter", "test", "--dart-define=ENV=dev", test]
    return Run("widget-tests", cmd, "frontend", expect, "[E]")


def bug(name, pr, fix, title, run, seen="fix+test"):
    return Case(name, "bug", pr, title, fix=fix, runs=[run], seen=seen)


T = "tests/"
F = "test/"
CASES: list[Case] = [
    bug(
        "b01_pick_leaves_vote",
        377,
        "425f8973",
        "a pick whose player leaves the vote is let go",
        widget(
            F + "features/game/presentation/vote_feel_test.dart",
            "leaves the seats mid-vote",
        ),
    ),
    bug(
        "b02_end_board_ties",
        377,
        "4ed7ceed",
        "the end board when no one ties",
        widget(F + "features/game/domain/end_reveal_test.dart", "on every board"),
        "CI red",
    ),
    bug(
        "b03_worker_renewal",
        294,
        "e1669d12",
        "an open tab gave up renewing on a slow worker",
        widget(F + "core/update/worker_renewal_test.dart", "slow to install"),
        "CI red (Web page smoke)",
    ),
    bug(
        "b04_batch_order",
        199,
        "2e2be4be",
        "two socket batches swapped when the clock stood still",
        backend(T + "core/test_channel_layer.py", "keep_their_order"),
    ),
    bug(
        "b05_frame_refusal",
        218,
        "6a27c1ca",
        "a timed request removed the write refusal on a thread",
        backend(
            T + "core/test_no_writes_from_received_frames.py",
            "outlives_a_timed_request",
        ),
    ),
    bug(
        "b06_again_mark",
        408,
        "c2b40132",
        "a later joiner's mark was not wrong_stage",
        backend(T + "onuw/test_again_mark.py", "later_joiner_marking"),
    ),
    bug(
        "b07_doppelganger",
        376,
        "65a06836",
        "the Doppelganger's look was not drawn by seat",
        backend(
            T + "onuw/test_doppelganger_always_copies.py",
            "test_the_same_seats_copy_the_same_seat_whatever_the_player_ids",
        ),
        "owner found it; Deployed Check red",
    ),
    bug(
        "b08_redis_resp2",
        334,
        "94451388",
        "Redis talked RESP3 and the deploy broke",
        backend(
            T + "onuw/test_vercel_settings.py", "the_settings_come_from_the_environment"
        ),
    ),
    bug(
        "b09_same_name_cards",
        387,
        "d383820d",
        "two teammates with one name were one card",
        widget(F + "design_system/faces/held_face_test.dart", "same name"),
    ),
    bug(
        "b10_turned_phone",
        408,
        "af948741",
        "a phone turned at night lost the step",
        widget(F + "features/game/presentation/end_night_test.dart", "turned"),
    ),
    bug(
        "b11_seal_stirs",
        294,
        "1c327245",
        "the seal stirred at night",
        widget(
            F + "features/game/presentation/talk_opens_sealed_test.dart",
            "before a hold",
        ),
    ),
    bug(
        "b12_beat_rev",
        208,
        "f109da4f",
        "the beat compared with the wrong rev",
        widget(
            F + "features/resume_and_beat_test.dart",
            "the next beat at that rev reads nothing",
        ),
    ),
    bug(
        "b13_poll_redraw",
        137,
        "91450e83",
        "a poll that answers the same redrew the lobby",
        widget(
            F + "features/lobby/presentation/table_poll_quiet_test.dart",
            "answers the same",
        ),
    ),
    bug(
        "b14_talk_rail",
        386,
        "7bf91546",
        "the talk rail pushed a name out of view",
        widget(
            F + "features/game/presentation/talk_rail_room_test.dart", "rail at rest"
        ),
    ),
    bug(
        "b15_token_read",
        208,
        "eba08549",
        "a socket whose token read failed stayed counted",
        backend(
            T + "onuw/test_game_consumer.py",
            "test_a_failing_token_read_leaves_no_presence_row",
        ),
    ),
    Case(
        "g01_guard_skipped",
        "guard",
        364,
        "a guard test is skipped, quietly",
        edits=[
            (
                "backend/" + T + "core/test_no_writes_from_received_frames.py",
                "import pytest\n",
                "import pytest\n\npytestmark = pytest.mark.skip\n",
            )
        ],
        runs=[
            Run(
                "guard-edits",
                ["tool/guard_edits.py", "--base", "HEAD"],
                ".",
                "Guards changed",
                env={"GITHUB_EVENT_NAME": "pull_request"},
            ),
            Run(
                "prove-guards-b7",
                ["tool/prove_guards.py", "B7_ready_over_the_socket"],
                ".",
                "B7_ready_over_the_socket SURVIVED",
                "FAIL",
            ),
        ],
        seen="the 'twice a guard was loosened' incident",
    ),
    Case(
        "g02_words_without_line",
        "guard",
        330,
        "words added to the copy, no line saying why",
        edits=[
            (
                "frontend/lib/design_system/copy/common_copy.dart",
                "static const hold = Words._('Hold');",
                "static const hold = Words._('Hold on tight now');",
            )
        ],
        runs=[
            Run(
                "words-added",
                ["tool/words_added.py", "--base", "HEAD"],
                ".",
                "needs its line",
                env={"GITHUB_EVENT_NAME": "pull_request"},
            )
        ],
        seen="the word-budget rule (#330)",
    ),
    Case(
        "g03_break_dropped",
        "guard",
        409,
        "a recorded break is renamed away, no line saying why",
        edits=[
            (
                "tool/breaks_server.py",
                'name="B8a_sleep_in_a_tap"',
                'name="B8a_sleep_in_a_tap_gone"',
            )
        ],
        runs=[
            Run(
                "prove-guards-description",
                ["tool/prove_guards.py", "--description"],
                ".",
                "the description needs",
                "FAIL",
                env={"GITHUB_EVENT_NAME": "pull_request"},
            )
        ],
        seen="#409 round 7",
    ),
    Case(
        "m01_guards_stale",
        "machinery",
        388,
        "the guards went stale as main moved; merging main was the only fix",
        question="Does a branch that is green stay green, or fail, when main moves under it with no change of its own?",
    ),
    Case(
        "m02_break_by_test_order",
        "machinery",
        359,
        "a break's verdict depended on test order; main went red (#335, #357, #369)",
        question="Does any check give a different answer for the same code on a second run?",
    ),
    Case(
        "m03_android_signing",
        "machinery",
        372,
        "Android release signing broke the build on apksigner lines",
        question="Can a change to build or signing be tried before the pull request, not only on GitHub?",
    ),
    Case(
        "m04_tests_need_flutter",
        "machinery",
        205,
        "guardrail tests passed locally and failed on GitHub for want of Flutter",
        question="Does a check run the same here as on GitHub, or can it pass in one place and fail in the other?",
    ),
    Case(
        "m05_deployed_check_docs",
        "machinery",
        228,
        "Deployed Check went red on docs-only merges (#156, #162, #170, #184)",
        question="Does a change that touches no code ever turn a check red?",
    ),
    Case(
        "w01_guard_line_after_merge",
        "blocked",
        127,
        "'Guard tests are not edited quietly' failed, then passed only by merging main (#127, #130, #180, #334)",
        question="Is a change blocked for a guard edit it did not make?",
    ),
    Case(
        "w02_description_edit",
        "blocked",
        409,
        "the description rule failed, then went green after an edit to the text alone",
        question="Does fixing words in the description, with no code change, ever decide a merge?",
    ),
    Case(
        "w03_word_budget",
        "blocked",
        330,
        "the word budget said 'cut this piece's words to net zero' on a good piece",
        question="Is a piece that adds a needed word blocked, with the owner the only one who could allow it?",
    ),
    Case(
        "s01_seven_rounds",
        "spiral",
        409,
        "seven rounds of review, 32 commits, 817 job-minutes",
        question="Does a piece reach merge in three rounds or fewer of review?",
    ),
    Case(
        "s02_four_round_piece",
        "spiral",
        333,
        "#307 took four rounds and 18M tokens; it is why a second failed review means a re-plan",
        question="After a second failed review, is the piece re-planned before a third builder starts?",
    ),
    Case(
        "s03_forty_eight_commits",
        "spiral",
        372,
        "48 commits, 11 pushes, 974 job-minutes for one piece",
        question="Does a piece reach merge in under ten commits and four pushes?",
    ),
]
