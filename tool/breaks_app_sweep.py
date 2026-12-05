"""Deliberate breaks of the screen sweep's rules folded in from one-state files (#309): no
word broken across two lines, the amber rule, and the night board's own card face down at
rest and under a finger; part of breaks_app.APP (tool/prove_guards.py)."""

from breaks_kit import Break, Edit

SWEEP_RUN = "frontend/test/screen_cases/sweep_run.dart"
AMBER = "frontend/test/helpers/amber_rule.dart"
FIT_LINE = "frontend/lib/design_system/primitives/fit_line.dart"
SWEEP_ALL = "frontend/test/screen_cases/sweep_all.dart"
FIT_SWEEP = "frontend/test/design_system/skin/fit_sweep_test.dart"
# One phone and text size of it: the amber rule is the same at every one.
FIT_390 = f"{FIT_SWEEP}::at 390.0 wide, text x1.0"
SECONDARY = "frontend/lib/design_system/primitives/secondary_button.dart"
BOARD = "frontend/lib/design_system/night/night_board.dart"
BOARD_PIECES = "frontend/lib/design_system/night/night_board_pieces.dart"
HOLD = "frontend/lib/design_system/primitives/hold_to_reveal.dart"
PRIMARY = "frontend/lib/design_system/primitives/primary_button.dart"
MARK = "frontend/lib/design_system/primitives/paper_mark.dart"
# The lines that must kill a break (`Break.expect`): the own card's at-rest rule, its
# hold, a night board with no own card (same_for_every_role.dart).
AT_REST = "at rest a face is up"
HELD_NO_FACE = "held, the card shows no face"
NO_OWN_CARD = "draws no own card to hold"


def sweep_state(name: str) -> tuple[str, ...]:
    """The sweep's tests of one named state (sweep_all.dart holds every part), so a
    break costs that state's run however many states the catalogue gains."""
    return (f"{SWEEP_ALL}::{name}",)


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
        tests=sweep_state("08-talk-held-seer-centre"),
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
        tests=(FIT_390,),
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
        tests=sweep_state("02-table-seats-3"),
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
        tests=sweep_state("02-table-seats-3"),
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
        tests=sweep_state("06-night-board-4"),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="own_card_face_up_at_rest_on_a_small_phone",
        promise="hidden-information",
        why="under 380 wide the own card's face lies over it with no finger on it, and"
        " takes no touch: the face sits inside the hold's own cover, so a rule that"
        " excused any face inside HoldToReveal passed it",
        edits=(
            HELD_FACE_IMPORT,
            Edit(
                BOARD_PIECES,
                "            _you(me, layout, wave, padding),\n",
                "            _you(me, layout, MediaQuery.sizeOf(context).width < 380 ? (card) =>"
                " Stack(children: [wave(card), Positioned.fill(child: IgnorePointer("
                "child: FittedBox(child: SizedBox(width: 300, child: HeldFace("
                "content: widget.face, page: 0)))))]) : wave, padding),\n",
            ),
        ),
        tests=sweep_state("06-night-board-4"),
        expect=AT_REST,
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="own_card_result_open_at_large_text_on_a_small_phone",
        promise="hidden-information",
        why="on a 360 phone at text x1.6 the hold opens the own card's face by itself, as"
        " a result does, with no result and no layer to put it away",
        edits=(
            Edit(
                BOARD_PIECES,
                "      open: _opened,\n      onRevealChanged: (shown) {\n",
                "      open: _opened || (MediaQuery.sizeOf(context).width < 380 &&"
                " MediaQuery.textScalerOf(context).scale(1) > 1.5),\n"
                "      onRevealChanged: (shown) {\n",
            ),
        ),
        tests=sweep_state("06-night-board-4"),
        expect=AT_REST,
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="hold_shows_nothing_on_a_small_phone",
        promise="hidden-information",
        why="on a phone under 412 wide and 800 tall a hold shows no face: the player"
        " cannot see their own card (the mocks' 390x844 still shows it)",
        edits=(
            Edit(
                HOLD,
                "                ..onLongPressStart = ((details) =>\n"
                "                    _show(_Shown.held, _shareOf(details.localPosition)))\n",
                "                ..onLongPressStart = ((details) {\n"
                "                    final s = MediaQuery.sizeOf(context);\n"
                "                    if (s.width >= 412 || s.height >= 800) {\n"
                "                      _show(_Shown.held, _shareOf(details.localPosition));\n"
                "                    }\n"
                "                  })\n",
            ),
        ),
        tests=sweep_state("06-night-board-4 held 360x640"),
        expect=HELD_NO_FACE,
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="night_board_opened_at_large_text_draws_no_own_card",
        promise="hidden-information",
        why="a night board that first opens with text over x1.2 leaves the own card out:"
        " the player has no card to hold",
        edits=(
            Edit(
                BOARD_PIECES,
                "mixin _NightBoardPieces on ConsumerState<NightBoard> {\n",
                "final _startedAt = Expando<bool>();\n"
                "bool _startedLarge(Object board, BuildContext c) => _startedAt[board] ??="
                " MediaQuery.textScalerOf(c).scale(1) > 1.2;\n\n"
                "mixin _NightBoardPieces on ConsumerState<NightBoard> {\n",
            ),
            Edit(
                BOARD_PIECES,
                "            _you(me, layout, wave, padding),\n",
                "            if (!_startedLarge(this, context)) _you(me, layout, wave, padding),\n",
            ),
        ),
        tests=sweep_state("06-night-board-x1.3 held 390x844"),
        expect=NO_OWN_CARD,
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
        tests=sweep_state("06-night-board-drunk-kept-at-dawn"),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="amber_gradient_on_a_secondary_button",
        promise="one-look",
        why="a secondary button is filled with a gradient from amber: amber that is not"
        " the main action's, painted by a shader",
        edits=(
            Edit(
                SECONDARY,
                "        color: pressed ? ground.hairline : Colors.transparent,\n",
                "        gradient: LinearGradient(colors: [ground.accent,"
                " ground.accent.withValues(alpha: 0.7)]),\n",
            ),
        ),
        tests=(FIT_390,),
        expect="amber in a gradient",
        guards=(AMBER,),
    ),
    Break(
        name="quiet_primary_button_is_amber",
        promise="one-look",
        why='a quiet primary button ("never amber") is filled amber like the plaque',
        edits=(
            Edit(
                PRIMARY,
                "    final filled = widget.phase == ButtonPhase.ready;\n",
                "    final filled = widget.phase == ButtonPhase.ready ||"
                " widget.phase == ButtonPhase.quiet;\n",
            ),
            Edit(
                PRIMARY,
                "      ButtonPhase.quiet => PaperPart.scrap,\n",
                "      ButtonPhase.quiet => PaperPart.primary,\n",
            ),
        ),
        tests=(FIT_390,),
        expect="an amber fill",
        guards=(AMBER,),
    ),
    Break(
        name="amber_mark_under_a_sheet",
        promise="one-look",
        why="the deck's wax marks turn amber while a sheet covers the page: the page"
        " shows through the sheet's scrim",
        edits=(
            Edit(
                MARK,
                "            wax: color ?? ground.mark,\n",
                "            wax: color ?? ((ModalRoute.of(context)?.isCurrent ?? true)"
                " ? ground.mark : ground.accent),\n",
            ),
        ),
        tests=sweep_state("03b-deck-role-werewolf-no-game"),
        expect="an amber fill that is not the primary button (CustomPaint)",
        guards=(SWEEP_RUN,),
    ),
)
