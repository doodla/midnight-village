"""The app faults `just play-exam` plants (tool/play_exam.py, PLANTED): each a small
realistic mistake a player would see, and the test that fails on it."""

from breaks_kit import Break, Edit

PLANTS: tuple[Break, ...] = (
    Break(
        name="talk_deck_four_to_a_row_or_words_alone",
        why="the talk's deck never takes fewer to a row: eight roles at 412 wide are"
        " drawn as words, no portraits",
        edits=(
            Edit(
                "frontend/lib/features/game/presentation/shell/talk_square.dart",
                "      for (var c = columns; c >= SquareMetrics.fewestColumns; c--)\n",
                "      for (var c = columns; c >= columns; c--)\n",
            ),
        ),
        tests=(
            "frontend/test/features/game/presentation/talk_deck_portraits_test.dart"
            "::http/game/me_discussion_choose_hunter has",
        ),
    ),
    Break(
        name="the_end_board_opens_without_its_art",
        why="the vote no longer warms the end board's art, so the board opens on a bare"
        " sky and its banner, roof and lantern arrive piece by piece",
        edits=(
            Edit(
                "frontend/lib/features/game/presentation/shell/vote_screen.dart",
                "      if (mounted) EndBoardArt.warm(context);\n",
                "      if (!mounted) EndBoardArt.warm(context);\n",
            ),
        ),
        tests=(
            "frontend/test/screen_cases/end_board_art_test.dart::"
            "12-end-village-one-hanged: its art was warmed by 09-vote",
        ),
    ),
    Break(
        name="the_seers_or_on_a_name",
        why="the Seer's rule keeps only its words' room, so the paper of her \"or\""
        " covers the foot of the name above it (06 with 4 players)",
        edits=(
            Edit(
                "frontend/lib/design_system/night/board_layout.dart",
                "    final ruleRoom = captionHeight + ruleSlack + 2 * labelBleed;\n",
                "    final ruleRoom = captionHeight + ruleSlack;\n",
            ),
        ),
        tests=("frontend/test/screen_cases/sweep_all.dart::06-night-board-4",),
    ),
)
