# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""The app's deliberate breaks (tool/prove_guards.py). They run where Flutter is: on GitHub in
"Analyze and Format"; locally when `flutter` is on PATH."""

from breaks_app_scans import SCANS
from breaks_app_still import ROLE_ALIKE
from breaks_kit import Break, Edit

NAME_TAG = "frontend/lib/design_system/primitives/name_tag.dart"
NAME_LINE = "            Flexible(child: FitLine(name, style: style)),\n"
SEND = "  Future<StageAnswer> _send(OutboxItem item) async {\n"
CARD_FLIGHT = "frontend/lib/design_system/feel/card_flight.dart"
CARD_FLIGHT_BOXES = "frontend/lib/design_system/feel/card_flight_boxes.dart"
SKIN_FIELD = "frontend/lib/design_system/primitives/skin_field.dart"
CUT_TITLE = "frontend/lib/design_system/primitives/cut_title.dart"
CUT_TITLE_LAYOUT = "frontend/lib/design_system/primitives/cut_title_layout.dart"
CUT_TITLE_TEST = "frontend/test/design_system/primitives/cut_title_test.dart"
# The sweep's run of 01 at every phone and text size (its cut title's rule among them).
SWEEP_01_JOIN = "frontend/test/screen_cases/sweep_1of4_test.dart::01-join"
CLOCK_BANNER = "frontend/lib/design_system/primitives/clock_banner.dart"
CLOCK_TEST = "frontend/test/screen_cases/clock_banner_test.dart"
CLOCK_08 = f"{CLOCK_TEST}::08-talk (text x1.0): its clock is the one banner"
CLOCK_06_SWAP = f"{CLOCK_TEST}::06-night-board-troublemaker (text x1.0): its clock is the one banner"
# The sweep's judge of what moves that nobody touched, on 01 (frontend/test/screen_cases/).
SETTLED_01_JOIN = (
    "frontend/test/screen_cases/settled_test.dart::"
    "01-join opens in place and a touch moves only its part"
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

APP: tuple[Break, ...] = (
    Break(
        name="F1_name_cut_in_the_string",
        promise="names-in-full",
        why="a name tag shows the first seven letters of a long name",
        edits=(
            Edit(
                NAME_TAG,
                NAME_LINE,
                "            Flexible(child: FitLine(name.length > 7 ? name.substring(0, 7)"
                " : name, style: style)),\n",
            ),
        ),
        tests=("frontend/test/design_system/primitives/fit_floor_test.dart",),
        survives="the render checks see drawn text only; a cut string is drawn whole"
        " (a later frontend piece)",
    ),
    Break(
        name="F3_outbox_waits_before_a_tap",
        promise="no-added-waits",
        why="the outbox waits 800 ms before it sends a tap",
        edits=(
            Edit(
                "frontend/lib/features/game/presentation/live_game_taps.dart",
                SEND,
                SEND
                + "    await Future<void>.delayed(const Duration(milliseconds: 800));\n",
            ),
        ),
        tests=("frontend/test/features/game/presentation/live_game_test.dart",),
    ),
    Break(
        name="a_text_size_written_in_a_widget",
        promise="one-look",
        why="a name tag sets its own text size",
        edits=(
            Edit(
                NAME_TAG,
                NAME_LINE,
                "            Flexible(child: FitLine(name, style: style.copyWith(fontSize: 13))),\n",
            ),
        ),
        tests=("frontend/test/design_system/skin/type_guard_test.dart",),
    ),
    Break(
        name="a_label_written_in_a_widget",
        promise="few-words",
        why="a name tag's screen-reader label is written in the widget",
        edits=(
            Edit(NAME_TAG, "      label: name,\n", "      label: 'Player $name',\n"),
        ),
        tests=("frontend/test/design_system/copy/widget_strings_test.dart",),
    ),
    Break(
        name="a_tag_reads_the_seconds",
        promise="screens-still",
        why="a primitive that is no clock reads the seconds",
        edits=(Edit(NAME_TAG, None, "\ntypedef _Seconds = ClockTick;\n"),),
        tests=("frontend/test/design_system/primitives/clock_users_test.dart",),
    ),
    Break(
        name="clock_takes_each_answer_as_now",
        promise="server-authoritative",
        why="each answer's Date resets the server's clock (the live host holds Date"
        " for seconds: the talk's clock jumped back every few seconds, 28 Nov 2026)",
        edits=(
            Edit(
                "frontend/lib/features/game/domain/server_clock.dart",
                "    if (_offset == null || offset > _offset!) _offset = offset;\n",
                "    _offset = offset;\n",
            ),
        ),
        tests=(
            "frontend/test/features/game/presentation/stage_clock_steady_test.dart",
        ),
    ),
    Break(
        name="clock_ignores_phone_clock_steps",
        promise="server-authoritative",
        why="the phone's clock set forward mid-game leaves the server's clock that far"
        " ahead for good (every later answer is a lower floor and is ignored)",
        edits=(
            Edit(
                "frontend/lib/features/game/domain/server_clock.dart",
                "        if (_offset case final offset?) _offset = offset - step;\n",
                "",
            ),
        ),
        tests=(
            "frontend/test/features/game/domain/server_clock_test.dart",
            "frontend/test/features/game/presentation/stage_clock_steady_test.dart",
        ),
    ),
    Break(
        name="a_field_lifts_with_its_focus",
        promise="screens-still",
        why="the name field's paper lifts while it has the focus, so a touch anywhere"
        " else (which drops the focus on the web) drops it as that part sinks",
        edits=(
            Edit(
                SKIN_FIELD,
                "          ? ConstrainedBox(\n              constraints: constraints,\n",
                "          ? Focus(canRequestFocus: false, skipTraversal: true,"
                " child: Builder(builder: (context) => ConstrainedBox(\n"
                "              constraints: constraints,\n",
            ),
            Edit(
                SKIN_FIELD,
                "                child: Align(alignment: Alignment.centerLeft, child: field),\n"
                "              ),\n            )\n",
                "                lifted: Focus.of(context).hasFocus,\n"
                "                child: Align(alignment: Alignment.centerLeft, child: field),\n"
                "              ),\n            )))\n",
            ),
        ),
        tests=(SETTLED_01_JOIN,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="the_home_foot_waits_for_its_numbers",
        promise="screens-still",
        why='01\'s foot takes its room only when "{n} at tables" arrives, so the form'
        " above jumps up after the first frame",
        edits=(
            Edit(
                "frontend/lib/features/lobby/presentation/join_ways.dart",
                "      maintainSize: true,\n",
                "      maintainSize: false,\n",
            ),
        ),
        tests=(SETTLED_01_JOIN,),
        guards=("frontend/test/helpers/settled_parts.dart",),
    ),
    Break(
        name="deal_button_silently_disabled",
        promise="few-words",
        why="Deal sits dimmed with no word of why when the table cannot deal",
        edits=(
            Edit(
                "frontend/lib/features/lobby/presentation/at_table_view.dart",
                "      CanDeal() || CannotDeal() => PrimaryButton(label: label, onPressed: deal),\n",
                "      CanDeal() => PrimaryButton(label: label, onPressed: deal),\n"
                "      CannotDeal() => PrimaryButton(label: label, onPressed: null),\n",
            ),
        ),
        tests=("frontend/test/design_system/primitives/main_button_rule_test.dart",),
    ),
    Break(
        name="talk_deck_four_to_a_row_or_words_alone",
        promise="one-look",
        why="the talk's deck never takes fewer to a row: eight roles at 412 wide are"
        " drawn as words, no portraits (the owner, 28 November 2026)",
        edits=(
            Edit(
                "frontend/lib/features/game/presentation/shell/talk_square.dart",
                "      for (var c = columns; c >= SquareMetrics.fewestColumns; c--)\n",
                "      for (var c = columns; c >= columns; c--)\n",
            ),
        ),
        tests=(
            "frontend/test/features/game/presentation/talk_deck_portraits_test.dart",
        ),
    ),
    Break(
        name="cobbles_plaque_at_the_start_of_its_row",
        promise="one-look",
        why="08's and 09's button sits left of the cobbles' middle on any phone wider"
        " than the button (the owner, 28 November 2026)",
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/square_foot.dart",
                "    alignment: Alignment.topCenter,\n",
                "",
            ),
        ),
        # Every shard of the sweep holds some 08 states.
        tests=("frontend/test/screen_cases/sweep_1of4_test.dart::08-talk",),
    ),
    Break(
        name="the_clock_slot_sized_to_its_number",
        promise="one-look",
        why="the clock banner's number takes its own width, so the title shifts as"
        ' the clock goes from minutes to seconds (the owner, 28 Nov 2026: "The timers'
        ' up top are all different styles and widths")',
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/clock_banner.dart",
                "            width: slotWidth(number),\n",
                "            width: ClockFigure.width(\n"
                "              format(countdown?.secondsNow ?? 0),\n"
                "              number,\n"
                "              TextScaler.noScaling,\n"
                "            ).ceilToDouble(),\n",
            ),
        ),
        tests=(
            "frontend/test/screen_cases/clock_banner_test.dart::"
            "08-talk (text x1.0): its clock is the one banner",
        ),
        guards=("frontend/test/screen_cases/clock_banner_test.dart",),
    ),
    Break(
        name="the_clock_line_comes_back",
        promise="one-look",
        why="a thin line runs along the clock banner's foot again (the owner, 29 Nov 2026:"
        ' "Drop the underlines.")',
        edits=(
            Edit(
                CLOCK_BANNER,
                "          child: _line,\n",
                "          child: (context) => Column(\n"
                "            mainAxisSize: MainAxisSize.min,\n"
                "            children: [\n"
                "              _line(context),\n"
                "              SizedBox(\n"
                "                height: 3,\n"
                "                width: double.infinity,\n"
                "                child: ColoredBox(color: context.ground.text),\n"
                "              ),\n"
                "            ],\n"
                "          ),\n",
            ),
        ),
        tests=(CLOCK_08,),
        guards=(CLOCK_TEST,),
    ),
    Break(
        name="the_candle_slot_follows_the_clock",
        promise="one-look",
        why="the candle's slot stands after the number only when the stage is timed, so"
        " the clock's rooms shift when a timed stage follows an untimed one",
        edits=(
            Edit(
                CLOCK_BANNER,
                "              end: -(candleGap + candle.width),\n",
                "              end: countdown == null ? 0 : -(candleGap + candle.width),\n",
            ),
        ),
        tests=(CLOCK_08,),
        guards=(CLOCK_TEST,),
    ),
    Break(
        name="the_candle_stands_under_the_pin",
        promise="one-look",
        why="the clock's candle is taller than the number's baseline less the pin, so its"
        " flame reaches the pin",
        edits=(
            Edit(
                "frontend/lib/design_system/skin/paper_parts.dart",
                "    this.clockCandle = 28,\n",
                "    this.clockCandle = 40,\n",
            ),
        ),
        tests=(CLOCK_08,),
        guards=(CLOCK_TEST,),
    ),
    Break(
        name="the_untimed_clock_shows_a_candle",
        promise="one-look",
        why="a stage with no deadline shows a whole candle, a gauge of a time nobody set",
        edits=(
            Edit(
                CLOCK_BANNER,
                "                  final share = reading.share;\n",
                "                  final share = reading.share ?? 1.0;\n",
            ),
            Edit(
                CLOCK_BANNER,
                "                  if (reading.seconds == null || share == null) {\n",
                "                  if (share.isNaN) {\n",
            ),
        ),
        tests=(CLOCK_08,),
        guards=(CLOCK_TEST,),
    ),
    Break(
        name="the_candle_never_burns_down",
        promise="one-look",
        why="the clock's candle stays whole to the end of the stage: it gauges nothing",
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/clock_candle.dart",
                "      lowWax + (1 - lowWax) * share.clamp(0.0, 1.0);\n",
                "      1.0;\n",
            ),
        ),
        tests=(CLOCK_08,),
        guards=(CLOCK_TEST,),
    ),
    Break(
        name="the_candle_takes_the_titles_room",
        promise="one-look",
        why="the candle's slot is added after the number on top of the banner's padding, so"
        " a title takes a second line or a smaller size it would not without the candle",
        edits=(
            Edit(
                CLOCK_BANNER,
                "              ),\n            ],\n          ),\n          if (context.dress.isPaper)\n",
                "              ),\n"
                "              if (context.dress.isPaper)\n"
                "                SizedBox(width: candle.width + candleGap),\n"
                "            ],\n          ),\n          if (context.dress.isPaper)\n",
            ),
        ),
        tests=(CLOCK_06_SWAP,),
        guards=(CLOCK_TEST,),
    ),
    Break(
        name="the_banner_title_ends_on_a_word_alone",
        promise="one-look",
        why="the title keeps its natural break even where a narrower width or a smaller"
        ' size keeps its last word company: "Who dies / today?" at 81% of its size',
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/fit_line.dart",
                "          if (noWidow) {\n",
                "          if (noWidow && text.isEmpty) {\n",
            ),
        ),
        tests=(
            "frontend/test/screen_cases/clock_banner_test.dart::"
            "09-vote (text x1.0): its clock is the one banner",
        ),
        guards=("frontend/test/screen_cases/clock_banner_test.dart",),
    ),
    Break(
        name="the_end_board_opens_without_its_art",
        promise="one-look",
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
        guards=("frontend/test/screen_cases/end_board_art_test.dart",),
    ),
    Break(
        name="the_seers_or_on_a_name",
        promise="names-in-full",
        why="the Seer's rule keeps only its words' room, so the paper of her \"or\""
        " covers the foot of the name above it (06 with 4 players)",
        edits=(
            Edit(
                "frontend/lib/design_system/night/board_layout.dart",
                "    final ruleRoom = captionHeight + ruleSlack + 2 * labelBleed;\n",
                "    final ruleRoom = captionHeight + ruleSlack;\n",
            ),
        ),
        tests=("frontend/test/screen_cases/sweep_3of4_test.dart::06-night-board-4",),
        guards=("frontend/test/screen_cases/sweep_run.dart",),
    ),
    Break(
        name="own_night_card_face_up_at_rest",
        promise="hidden-information",
        why="the night board's own card draws its face with no finger on it (the"
        " owner, 28 November 2026: the own role card is hidden as well)",
        edits=(
            Edit(
                "frontend/lib/design_system/night/night_board.dart",
                "import '../faces/face_content.dart';\n",
                "import '../faces/face_content.dart';\nimport '../faces/held_face.dart';\n",
            ),
            Edit(
                "frontend/lib/design_system/night/night_board_pieces.dart",
                "            _you(me, layout, wave, padding),\n",
                "            _you(me, layout, (card) => Stack(children: [wave(card),"
                " Positioned.fill(child: FittedBox(child: SizedBox(width: 300,"
                " child: HeldFace(content: widget.face, page: 0))))]), padding),\n",
            ),
        ),
        tests=("frontend/test/screen_cases/own_card_hidden_test.dart",),
        guards=("frontend/test/helpers/same_for_every_role.dart",),
    ),
    Break(
        name="card_flight_two_cards_at_once",
        promise="one-look",
        why="as the night opens the board's own card shows while 04's card is still"
        " flying to it: two cards (the owner, 28 November 2026: one card moves)",
        edits=(
            Edit(
                CARD_FLIGHT,
                "    _spot.hidden.value = true;\n",
                "",
            ),
        ),
        tests=("frontend/test/features/game/presentation/card_flight_shell_test.dart",),
    ),
    Break(
        name="card_flight_from_a_fixed_place",
        promise="one-look",
        why="the carried card takes off from the top of the screen, not from where"
        " 04's card was: it jumps at take-off",
        edits=(
            Edit(
                CARD_FLIGHT,
                "    _from = rect;\n",
                "    _from = Offset.zero & rect.size;\n",
            ),
        ),
        tests=("frontend/test/features/game/presentation/card_flight_shell_test.dart",),
    ),
    Break(
        name="card_flight_face_back_on_release",
        promise="one-look",
        why="a face up on 04 as the night opens (held, or let go and still turning"
        " back) stays in sight there while its back flies: two own cards, one face up",
        edits=(
            Edit(
                CARD_FLIGHT,
                "    child: _Hide(spot: _spot, child: widget.child),\n",
                "    child: widget.child,\n",
            ),
        ),
        tests=("frontend/test/features/game/presentation/card_flight_shell_test.dart",),
    ),
    Break(
        name="card_flight_squashed_by_a_turn",
        promise="one-look",
        why="the night opens while 04's card is turning: the flight takes off from the"
        " turned card's bounding box, so the flying back is a narrow strip until it lands",
        edits=(
            Edit(
                CARD_FLIGHT_BOXES,
                "    if (size.isEmpty) return box;\n",
                "    return box;\n",
            ),
        ),
        tests=(
            "frontend/test/design_system/feel/card_flight_test.dart",
            "frontend/test/features/game/presentation/card_flight_shell_test.dart",
        ),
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
        " elsewhere it jumps up when \"Go there\" takes the room of the opening's Join",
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
        edits=(Edit(WIDENED, WIDENED_FIRST, WIDENED_FIRST + "  '01-join@360x640': 'parked',\n"),),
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
        edits=(Edit(WIDENED, WIDENED_FIRST, WIDENED_FIRST + "  '01-join-closed': 'parked',\n"),),
        tests=(
            f"{REGISTRY}::the widened settled to-do names one swept state at one phone each",
        ),
    ),
)
APP += ROLE_ALIKE
APP += SCANS
