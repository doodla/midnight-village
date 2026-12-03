"""Deliberate breaks of the screen sweep's rules folded in from one-state files (#309): no
word broken across two lines, the amber rule, and the night board's own card face down;
part of breaks_app.APP (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

SWEEP_RUN = "frontend/test/screen_cases/sweep_run.dart"
AMBER = "frontend/test/helpers/amber_rule.dart"
FIT_LINE = "frontend/lib/design_system/primitives/fit_line.dart"
SWEEP_ALL_PARTS = tuple(
    f"frontend/test/screen_cases/sweep_{n}of4_test.dart" for n in range(1, 5)
)
FIT_SWEEP = "frontend/test/design_system/skin/fit_sweep_test.dart"
SECONDARY = "frontend/lib/design_system/primitives/secondary_button.dart"

SWEEP_RULES: tuple[Break, ...] = (
    Break(
        name="a_long_word_broken_mid_word",
        promise="names-in-full",
        why="FitWords no longer sets its text smaller when its longest word is wider than"
        ' the room: at large text on a small phone a long word breaks across two lines',
        edits=(
            Edit(
                FIT_LINE,
                "          var factor = widest > room ? room / widest * _safety : 1.0;\n",
                "          var factor = 1.0;\n",
            ),
        ),
        tests=SWEEP_ALL_PARTS,
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="amber_words_on_a_secondary_button",
        promise="one-look",
        why="a secondary button's words are lantern amber: amber that is not the main"
        " action's fill",
        edits=(
            Edit(
                SECONDARY,
                "          .copyWith(color: enabled ? ground.text : ground.faintText);\n",
                "          .copyWith(color: enabled ? ground.accent : ground.faintText);\n",
            ),
        ),
        tests=(FIT_SWEEP,),
        guards=(AMBER,),
    ),
)
