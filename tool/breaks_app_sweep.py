"""Deliberate breaks of the screen sweep's rules folded in from one-state files (#309): no
word broken across two lines, the amber rule, and the night board's own card face down at
rest and under a finger; part of breaks_app.APP (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

SWEEP_RUN = "frontend/test/screen_cases/sweep_run.dart"
AMBER = "frontend/test/helpers/amber_rule.dart"
FIT_LINE = "frontend/lib/design_system/primitives/fit_line.dart"
SWEEP_ALL_PARTS = tuple(
    f"frontend/test/screen_cases/sweep_{n}of4_test.dart" for n in range(1, 5)
)
FIT_SWEEP = "frontend/test/design_system/skin/fit_sweep_test.dart"
SECONDARY = "frontend/lib/design_system/primitives/secondary_button.dart"
BOARD = "frontend/lib/design_system/night/night_board.dart"
BOARD_PIECES = "frontend/lib/design_system/night/night_board_pieces.dart"


def sweep_states(name: str) -> tuple[str, ...]:
    """Every part of the sweep, each run on the states whose name holds `name`: a state
    added to the catalogue moves states between the parts, never out of all of them."""
    return tuple(f"{part}::{name}" for part in SWEEP_ALL_PARTS)


HELD_FACE_IMPORT = Edit(
    BOARD,
    "import '../faces/face_content.dart';\n",
    "import '../faces/face_content.dart';\nimport '../faces/held_face.dart';\n",
)

SWEEP_RULES: tuple[Break, ...] = (
    Break(
        name="a_long_word_broken_mid_word",
        promise="names-in-full",
        why="FitWords no longer sets its text smaller when its longest word is wider than"
        " the room: at large text on a small phone a long word breaks across two lines",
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
        why="a secondary button's words are lantern amber in the plain dress: amber that"
        " is not the main action's fill (the component sheet draws the plain dress)",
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
    Break(
        name="amber_words_on_a_paper_secondary_button",
        promise="one-look",
        why="on Shadow paper a secondary button's words are amber (02's \"Play with n\")",
        edits=(
            Edit(
                SECONDARY,
                "          color: PaperPiece.inkOf(context, PaperPart.scrap, locked: !enabled),\n",
                "          color: enabled ? context.ground.accent"
                " : PaperPiece.inkOf(context, PaperPart.scrap, locked: !enabled),\n",
            ),
        ),
        tests=sweep_states("02-table"),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="secondary_button_dressed_as_the_plaque",
        promise="one-look",
        why="a secondary button is cut from the amber plaque's paper: a second amber fill"
        " that is no primary button",
        edits=(
            Edit(
                SECONDARY,
                "            part: PaperPart.scrap,\n            id: widget.label,\n",
                "            part: PaperPart.primary,\n            id: widget.label,\n",
            ),
        ),
        tests=sweep_states("02-table"),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="amber_ground_round_the_own_card",
        promise="one-look",
        why="the own card's place on the night board is filled amber (a Container's"
        " colour, painted as a ColoredBox): amber that is not a button",
        edits=(
            Edit(
                BOARD_PIECES,
                "            _you(me, layout, wave, padding),\n",
                "            Container(color: context.ground.accent,"
                " child: _you(me, layout, wave, padding)),\n",
            ),
        ),
        tests=sweep_states("06-night-board"),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="own_card_face_up_at_rest_on_a_small_phone",
        promise="hidden-information",
        why="under 380 wide or with text over x1.2 the own card's face lies over it with"
        " no finger on it, and takes no touch (the old one-size check passed it)",
        edits=(
            HELD_FACE_IMPORT,
            Edit(
                BOARD_PIECES,
                "            _you(me, layout, wave, padding),\n",
                "            _you(me, layout, (MediaQuery.sizeOf(context).width < 380"
                " || MediaQuery.textScalerOf(context).scale(1) > 1.2) ? (card) =>"
                " Stack(children: [wave(card), Positioned.fill(child: IgnorePointer("
                "child: FittedBox(child: SizedBox(width: 300, child: HeldFace("
                "content: widget.face, page: 0)))))]) : wave, padding),\n",
            ),
        ),
        tests=sweep_states("06-night-board"),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="result_layer_covers_only_the_seats",
        promise="one-look",
        why="the layer that puts an opened result away at the first touch covers only"
        " the top of the board: a touch on the main action does nothing",
        edits=(
            Edit(
                BOARD_PIECES,
                "          Positioned.fill(\n            child: UntilTouched(\n",
                "          Positioned(top: 0, left: 0, right: 0, height: 320,\n"
                "            child: UntilTouched(\n",
            ),
        ),
        tests=sweep_states("06-night-board"),
        guards=(SWEEP_RUN,),
    ),
)
