# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The app's deliberate breaks of the promise that a screen stands still unless it is touched
(tool/prove_guards.py; the rest of the app's are in breaks_app.py, which ends with these)."""

from breaks_kit import Break, Edit

CUT_TITLE = "frontend/lib/design_system/primitives/cut_title.dart"
CUT_TITLE_LAYOUT = "frontend/lib/design_system/primitives/cut_title_layout.dart"
CUT_TITLE_TEST = "frontend/test/design_system/primitives/cut_title_test.dart"
# The sweep's run of 01 at every phone and text size (its cut title's rule among them).
SWEEP_01_JOIN = "frontend/test/screen_cases/sweep_1of4_test.dart::01-join"
# The sweep's judge of what moves that nobody touched, on 01 (frontend/test/screen_cases/).
SETTLED_01_JOIN = (
    "frontend/test/screen_cases/settled_test.dart::"
    "01-join opens in place and a touch moves only its part"
)
SETTLED_03_DECK = (
    "frontend/test/screen_cases/settled_test.dart::"
    "03-deck opens in place and a touch moves only its part"
)
SETTLED_04_CARD = (
    "frontend/test/screen_cases/settled_test.dart::"
    "04-your-card opens in place and a touch moves only its part"
)
SETTLED_06_BOARD = (
    "frontend/test/screen_cases/settled_test.dart::"
    "06-night-board opens in place and a touch moves only its part"
)
# The same judge on a player who opens the app: the opening, then 01 crossfading in.
SETTLED_01_OPENED = (
    "frontend/test/screen_cases/settled_test.dart::"
    "01-join-returning-opened opens in place and a touch moves only its part"
)
# Seated elsewhere: the opening from a link, then 01 with "Go there" in its Join's place.
SETTLED_01_ELSEWHERE = (
    "frontend/test/screen_cases/settled_test.dart::"
    "01-join-link-elsewhere opens in place and a touch moves only its part"
)
# The widened settled to-do (exact keys) and the two rules that keep it shrinking.
WIDENED = "frontend/test/screen_cases/settled_widened_not_yet.dart"
WIDENED_FIRST = "const settledWidenedNotYet = {\n"
REGISTRY = "frontend/test/screen_cases/screen_registry_test.dart"
SKIN_FIELD = "frontend/lib/design_system/primitives/skin_field.dart"
STEADY_CARET = "frontend/test/design_system/primitives/steady_caret_test.dart"
REST_FOCUS = "frontend/test/screen_cases/rest_focus_test.dart"
STILL_SCREEN = "frontend/test/helpers/still_screen.dart"
SWEEP_01_REST = tuple(
    f"frontend/test/screen_cases/sweep_{n}of4_test.dart::01-join at rest"
    for n in range(1, 5)
)


STILL: tuple[Break, ...] = (
    Break(
        name="a_tap_part_with_no_press",
        promise="screens-still",
        why="the paper place round your own card on 06 takes a tap (it picks the card)"
        " and shows nothing under the finger",
        edits=(
            Edit(
                "frontend/lib/design_system/night/night_board_pieces.dart",
                "      cover: (teaching) => Pressable(\n",
                "      cover: (teaching) => Pressable(\n        enabled: false,\n",
            ),
        ),
        tests=(SETTLED_06_BOARD,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="a_stepper_name_takes_a_hold_and_shows_nothing",
        promise="screens-still",
        why="03's word Players takes a hold (practice players) and shows nothing under the"
        " finger: a part among the first a sweep touches is still asked for its press",
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/value_stepper.dart",
                "            child: Pressable(\n",
                "            child: Pressable(\n              enabled: false,\n",
            ),
        ),
        tests=(SETTLED_03_DECK,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="a_card_pressed_twice",
        promise="screens-still",
        why="04's card draws its press in a layer of its own inside the hold's, so one"
        " touch presses the card and the hold round it at once",
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/face_down_card_press.dart",
                "      child: child,\n",
                "      child: PressLayer(press: press, child: child),\n",
            ),
        ),
        tests=(SETTLED_04_CARD,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="the_village_moves_with_the_body_under_it",
        promise="screens-still",
        why="01's picture is placed by the body under it (lower behind the opening's"
        " short body than behind 01's form), so it jumps when 01 takes the opening's place",
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/screen_frame.dart",
                "                foot: box.maxHeight + keyboard - foot,\n",
                "                foot: box.maxHeight + keyboard - foot + (body is CutTitle ? 88 : 0),\n",
            ),
        ),
        tests=(SETTLED_01_OPENED,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="the_opening_title_stands_apart_from_01s",
        promise="screens-still",
        why="the opening keeps only part of 01's form's room under its title, so the title"
        " jumps when 01 takes its place",
        edits=(
            Edit(
                "frontend/lib/features/lobby/presentation/join_screen.dart",
                "          height: Space.lgPlus + JoinView.formRoom(context, link: link),\n",
                "          height: Space.lgPlus + JoinView.formRoom(context, link: link) / 2,\n",
            ),
        ),
        tests=(SETTLED_01_OPENED,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="cut_title_grows_with_the_text_size",
        promise="one-look",
        why="01's cut title is sized by the phone's text size, so at large text it"
        " grows and takes the room of the name field and the buttons",
        edits=(
            Edit(
                CUT_TITLE,
                "    final style = skin.typography.heroTitle;\n",
                "    final style = skin.typography.heroTitle.copyWith(fontSize: MediaQuery"
                ".textScalerOf(context).scale(skin.typography.heroTitle.fontSize!));\n",
            ),
        ),
        tests=(CUT_TITLE_TEST, SWEEP_01_JOIN),
        guards=(
            "frontend/test/helpers/cut_title_rules.dart",
            "frontend/test/screen_cases/sweep_run.dart",
        ),
    ),
    Break(
        name="cut_title_hand_jitters_at_run_time",
        promise="screens-still",
        why="the cut title's letters are turned from the clock, so every build and"
        " every phone draws a different title",
        edits=(
            Edit(
                "frontend/lib/design_system/skin/paper_parts.dart",
                "    var x = seed % _modulus;\n",
                "    var x = DateTime.now().microsecondsSinceEpoch % _modulus;\n",
            ),
        ),
        tests=(CUT_TITLE_TEST,),
    ),
    Break(
        name="cut_title_never_gives_way",
        promise="one-look",
        why="on a short phone the cut title keeps its full size and pushes the form"
        " down instead of being set smaller",
        edits=(
            Edit(
                CUT_TITLE_LAYOUT,
                "    final room = math.min(constraints.maxHeight, _room ?? double.infinity);\n",
                "    final room = double.infinity;\n",
            ),
        ),
        tests=(CUT_TITLE_TEST,),
    ),
    Break(
        name="the_cut_title_stands_on_the_form",
        promise="screens-still",
        why="01's title is placed by the form under it, not by the page, so seated"
        ' elsewhere it jumps up when "Go there" takes the room of the opening\'s Join',
        edits=(
            Edit(
                "frontend/lib/features/lobby/presentation/join_view.dart",
                "                  hold: JoinView.formRoom(context, link: link != null),\n",
                "",
            ),
        ),
        tests=(SETTLED_01_ELSEWHERE,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="a_state_that_holds_is_parked",
        promise="guards-hold",
        why="a state the settled check holds is put on its to-do, so the check"
        " quietly stops holding it",
        edits=(
            Edit(
                WIDENED,
                WIDENED_FIRST,
                WIDENED_FIRST + "  '01-join@360x640': 'parked',\n",
            ),
        ),
        tests=(
            f"{REGISTRY}::the widened settled to-do only shrinks: nothing is added to it",
            "frontend/test/screen_cases/settled_test.dart::"
            "01-join@360x640 still moves, or it leaves the to-do",
        ),
    ),
    Break(
        name="a_prefix_parks_every_state_under_it",
        promise="guards-hold",
        why="a to-do key without its phone parks every state whose id starts with it,"
        " a new one too, at every phone",
        edits=(
            Edit(
                WIDENED,
                WIDENED_FIRST,
                WIDENED_FIRST + "  '01-join-closed': 'parked',\n",
            ),
        ),
        tests=(
            f"{REGISTRY}::the widened settled to-do names one swept state at one phone each",
        ),
    ),
    Break(
        name="the_caret_blinks_again",
        promise="screens-still",
        why="a focused field's caret blinks twice a second again: on the web each blink"
        " draws the whole screen, so 01 asks for a frame every 500 ms while it is open",
        edits=(
            Edit(
                SKIN_FIELD,
                "    EditableText.debugDeterministicCursor = true;\n",
                "    EditableText.debugDeterministicCursor = false;\n",
            ),
        ),
        tests=(STEADY_CARET, *SWEEP_01_REST),
        guards=("frontend/test/screen_cases/sweep_run.dart",),
    ),
    Break(
        name="a_field_is_a_named_source_of_frames",
        promise="guards-hold",
        why="the rest rule names SkinField as a source allowed to ask for frames (as it"
        " did for the blinking caret), so a field that blinks passes at rest",
        edits=(
            Edit(
                STILL_SCREEN,
                "const restSources = {\n",
                "const restSources = {\n  'SkinField': 'the caret',\n",
            ),
        ),
        tests=(REST_FOCUS,),
        guards=(STILL_SCREEN,),
    ),
)
