"""The app's recorded breaks (tool/prove_guards.py): the own card on the night board stays
face down at rest and shows under a finger; what 08 draws before a hold tells nothing of
the night (breaks_app_roles.py)."""

from breaks_app_roles import ROLES
from breaks_kit import Break, Edit

BOARD = "frontend/lib/design_system/night/night_board.dart"
BOARD_PIECES = "frontend/lib/design_system/night/night_board_pieces.dart"
HOLD = "frontend/lib/design_system/primitives/hold_to_reveal.dart"
# The lines that must kill a break (`Break.expect`): the own card's at-rest rule, its
# hold, a night board with no own card (same_for_every_role.dart).
AT_REST = "at rest a face is up"
HELD_NO_FACE = "held, the card shows no face"
NO_OWN_CARD = "draws no own card to hold"


def sweep_state(name: str) -> tuple[str, ...]:
    """The sweep's tests of one named state (sweep_all.dart holds every part)."""
    return (f"frontend/test/screen_cases/sweep_all.dart::{name}",)


HELD_FACE_IMPORT = Edit(
    BOARD,
    "import '../faces/face_content.dart';\n",
    "import '../faces/face_content.dart';\nimport '../faces/held_face.dart';\n",
)

APP: tuple[Break, ...] = (
    Break(
        name="own_night_card_face_up_at_rest",
        why="the night board's own card draws its face with no finger on it",
        edits=(
            HELD_FACE_IMPORT,
            Edit(
                BOARD_PIECES,
                "            _you(me, layout, wave, padding),\n",
                "            _you(me, layout, (card) => Stack(children: [wave(card),"
                " Positioned.fill(child: FittedBox(child: SizedBox(width: 300,"
                " child: HeldFace(content: widget.face, page: 0))))]), padding),\n",
            ),
        ),
        tests=sweep_state("06-night-board-4"),
        expect=AT_REST,
    ),
    Break(
        name="own_card_face_up_at_rest_on_a_small_phone",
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
    ),
    Break(
        name="own_card_result_open_at_large_text_on_a_small_phone",
        why="on a 360 phone at text x1.6 the hold opens the own card's face by itself, as"
        " a result does, with no result and no layer to put it away",
        edits=(
            Edit(
                BOARD_PIECES,
                "      open: _opened,\n      faceKey: widget.link?.face,\n",
                "      open: _opened || (MediaQuery.sizeOf(context).width < 380 &&"
                " MediaQuery.textScalerOf(context).scale(1) > 1.5),\n"
                "      faceKey: widget.link?.face,\n",
            ),
        ),
        tests=sweep_state("06-night-board-4"),
        expect=AT_REST,
    ),
    Break(
        name="hold_shows_nothing_on_a_small_phone",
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
    ),
    Break(
        name="night_board_opened_at_large_text_draws_no_own_card",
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
    ),
    *ROLES,
)
