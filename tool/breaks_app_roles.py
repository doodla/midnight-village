"""More of the app's deliberate breaks (tool/prove_guards.py; breaks_app.py is at its line
limit and ends with these): what a phone draws before a hold tells nothing of the night, and
what a finger and a screen reader reach on every screen (the sweep's reach rule)."""

from breaks_app_sweep import SWEEP_ALL
from breaks_kit import Break, Edit

TALK = "frontend/lib/features/game/presentation/shell/talk_screen.dart"
SEALED_TEST = "frontend/test/features/game/presentation/talk_opens_sealed_test.dart"
# One role that woke against the one that slept, the hold learned (same_for_every_role.dart).
SEER_AS_VILLAGER = (
    f"{SEALED_TEST}::08 before a hold, the hold learned: me_discussion_choose_seer draws as"
    " me_discussion_choose_villager, every frame"
)
# The same, before the hold is learned: the seal stirs at a tap.
SEER_UNTAUGHT = SEER_AS_VILLAGER.replace("the hold learned", "the hold not learned")
# A Doppelganger who copied a sleeper, against a Villager who slept at her table.
DOPPELGANGER_HUNTER = (
    f"{SEALED_TEST}::08 before a hold, the hold learned: me_discussion_choose_doppelganger_hunter"
    " draws as me_discussion_beside_doppelganger_hunter, every frame"
)
PLAYER_SEAL = "frontend/lib/design_system/primitives/player_seal.dart"
HELD_FIELD = (
    "  /// The note is held (or shown to a screen reader).\n  var _held = false;\n"
)
HELPER = (
    "frontend/test/helpers/same_for_every_role.dart",
    "frontend/test/helpers/same_for_every_role_compare.dart",
    "frontend/test/helpers/same_for_every_role_frames.dart",
)
NOTE_GAP = (
    "                        Center(child: _note(me, pressed: _held)),\n"
    "                        const SizedBox(height: Space.md),\n"
)


NOTE = "frontend/lib/design_system/primitives/sealed_note.dart"
SWEEP_RUN = "frontend/test/screen_cases/sweep_run.dart"
SWEEP_TABLE = f"{SWEEP_ALL}::02-table-4"
SWEEP_DECK = f"{SWEEP_ALL}::03-deck-seats-8"
STEPPER = "frontend/lib/design_system/primitives/value_stepper.dart"
ROLE_CARD = "frontend/lib/design_system/primitives/role_card.dart"
CHIPS = "frontend/lib/design_system/primitives/chips.dart"
SHEET = "frontend/lib/design_system/primitives/sheet_scaffold.dart"
REACH = "frontend/test/helpers/reach.dart"
SWEEP_ROLE_SHEET = f"{SWEEP_ALL}::03b-deck-role-werewolf-no-game"
NOTE_AT = "                  Center(child: _note(me, pressed: _held)),\n"


def _talk_leak(
    name: str, why: str, old: str, new: str, *more: Edit, test: str = SEER_AS_VILLAGER
) -> Break:
    return Break(
        name=name,
        promise="hidden-information",
        why=why,
        edits=(Edit(TALK, old, new), *more),
        tests=(test,),
        guards=HELPER,
    )


PENDING = "frontend/lib/features/game/presentation/shell/pending_names.dart"
OWN_SEAL = (
    "                  state: PendingNames.stateOf(me, seat.id, gone: widget.gone),\n"
)
SEAL_AT = (
    "                child: PlayerSeal(\n"
    "                  name: seat.name,\n"
    "                  token: seat.token,\n"
    "                  state: PendingNames.stateOf(me, seat.id, gone: widget.gone),\n"
    "                  onTap: () => _tap(seat.id),\n"
    "                ),\n"
)


def _tag_leak(
    name: str, why: str, new: str, *more: Edit, test: str = SEER_AS_VILLAGER
) -> Break:
    return Break(
        name=name,
        promise="hidden-information",
        why=why,
        edits=(Edit(PENDING, OWN_SEAL, new), *more),
        tests=(test,),
        guards=HELPER,
    )


ROLES: tuple[Break, ...] = (
    _talk_leak(
        "talk_note_words_by_night",
        "the sealed note's words change for a player whose night told them something",
        "            label: TalkCopy.myNight,\n",
        "            label: me.hasUnseenResults ? 'My night *' : TalkCopy.myNight,\n",
    ),
    _talk_leak(
        "talk_note_gap_by_night",
        "the sealed note sits 6 px higher for a player whose night told them something",
        NOTE_GAP,
        NOTE_GAP.replace(
            "const SizedBox(height: Space.md)",
            "SizedBox(height: me.hasUnseenResults ? Space.md + 6 : Space.md)",
        ),
    ),
    _talk_leak(
        "talk_note_spoken_by_night",
        'a screen reader hears "My night, new" for a player whose night told them something',
        "      target: TalkCopy.myNight,\n",
        "      target: me.hasUnseenResults ? 'My night, new' : TalkCopy.myNight,\n",
    ),
    _talk_leak(
        "talk_seal_stirs_by_night",
        "the seal stirs by itself for a player whose night told them something",
        "            stir: _stirs,\n",
        "            stir: me.hasUnseenResults ? _stirs + 1 : _stirs,\n",
    ),
    # One per kind of hole the first recorder had (the review of #292 planted 18).
    _talk_leak(
        "talk_flap_painted_by_night",
        "the note's flap is painted in another colour for a player whose night told them"
        " something: a painter's field, which no widget says (the pixels show it)",
        "            stir: _stirs,\n",
        "            stir: _stirs,\n            woke: me.hasUnseenResults,\n",
        Edit(
            NOTE,
            "    this.stir = 0,\n  });",
            "    this.stir = 0,\n    this.woke = false,\n  });\n  final bool woke;",
        ),
        Edit(
            NOTE,
            "painter: _FlapPainter(fold: fold, face: face)",
            "painter: _FlapPainter(fold: fold, face: widget.woke ? fold : face)",
        ),
    ),
    _talk_leak(
        "talk_note_moves_late_by_night",
        "the note jumps 3 s after the talk opens, for a player whose night told them"
        " something: after any fixed length a test might watch for",
        NOTE_AT,
        "                  Center(\n"
        "                    child: TweenAnimationBuilder<double>(\n"
        "                      tween: Tween(begin: 0, end: me.hasUnseenResults ? 1 : 0),\n"
        "                      duration: const Duration(seconds: 4),\n"
        "                      builder: (context, t, note) => Transform.translate(\n"
        "                        offset: Offset(0, t > 0.8 ? 2 : 0),\n"
        "                        child: note,\n"
        "                      ),\n"
        "                      child: _note(me, pressed: _held),\n"
        "                    ),\n"
        "                  ),\n",
    ),
    _talk_leak(
        "talk_tap_stirs_by_night",
        "a short tap on the note stirs the seal for a player whose night told them something,"
        " though the hold is learned",
        "          if (!_learned) setState(() => _stirs++);",
        "          if (!_learned || widget.me.hasUnseenResults) setState(() => _stirs++);",
    ),
    _talk_leak(
        "talk_note_selected_by_night",
        'a screen reader says "selected" on the note for a player whose night told them'
        " something",
        NOTE_AT,
        "                  Center(\n"
        "                    child: Semantics(\n"
        "                      selected: me.hasUnseenResults,\n"
        "                      child: _note(me, pressed: _held),\n"
        "                    ),\n"
        "                  ),\n",
    ),
    _talk_leak(
        "talk_buzzes_by_night",
        "the phone buzzes as the talk opens for a player whose night told them something",
        "    final me = widget.me;\n    final least = math.max(",
        "    final me = widget.me;\n"
        "    if (me.hasUnseenResults) HapticFeedback.heavyImpact();\n"
        "    final least = math.max(",
        Edit(
            TALK,
            "import 'package:material_ui/material_ui.dart';\n",
            "import 'package:material_ui/material_ui.dart';\nimport 'package:flutter/services.dart';\n",
        ),
    ),
    _talk_leak(
        "talk_headline_by_night",
        'the clock\'s title says "You woke." for a player whose night told them something:'
        " inside the clock, which once was excused whole",
        "topSlot: ClockBanner(title: TalkCopy.headline,",
        "topSlot: ClockBanner(title: me.hasUnseenResults ? 'You woke.' : TalkCopy.headline,",
    ),
    _tag_leak(
        "talk_board_by_night",
        "the board lays the player's own seal flat while they are still to go when their"
        " night told them something: on the seals on the shelf, where the square once was"
        " excused whole",
        "                  state: seat.id == me.playerId && me.hasUnseenResults\n"
        "                      ? TagState.plain\n"
        "                      : PendingNames.stateOf(me, seat.id, gone: widget.gone),\n",
    ),
    _talk_leak(
        "talk_screen_tinted_by_night",
        "the talk is tinted red around its view for a player whose night told them something:"
        " outside the part a comparison once watched",
        "    final me = widget.game.me;\n    return TalkView(",
        "    final me = widget.game.me;\n"
        "    return ColoredBox(\n"
        "      color: me.hasUnseenResults ? const Color(0xffff0000) : const Color(0x00000000),\n"
        "      child: TalkView(",
        Edit(
            TALK,
            "      gone: PendingNames.goneOf(me, widget.game.presence),\n    );\n",
            "      gone: PendingNames.goneOf(me, widget.game.presence),\n    ));\n",
        ),
    ),
    # One per hole the second review found (four of the nine it planted).
    _tag_leak(
        "talk_board_for_a_copied_sleeper",
        "the board lays the own seal flat of a Doppelganger who copied a sleeper:"
        " a role alone at its table, once compared only across tables",
        "                  state:\n"
        "                      seat.id == me.playerId &&\n"
        "                          me.dealt == RoleId.doppelganger &&\n"
        "                          me.nightResultCount == 1\n"
        "                      ? TagState.plain\n"
        "                      : PendingNames.stateOf(me, seat.id, gone: widget.gone),\n",
        Edit(
            PENDING,
            "import '../../../../design_system/layout/space.dart';\n",
            "import '../../../../design_system/layout/space.dart';\n"
            "import '../../../../design_system/models/role.dart';\n",
        ),
        test=DOPPELGANGER_HUNTER,
    ),
    _talk_leak(
        "talk_untaught_tap_by_night",
        "before the hold is learned, a short tap stirs the seal only for a player whose night"
        " told them nothing",
        "          if (!_learned) setState(() => _stirs++);",
        "          if (!_learned && !widget.me.hasUnseenResults) setState(() => _stirs++);",
        test=SEER_UNTAUGHT,
    ),
    _talk_leak(
        "talk_nudges_late_by_night",
        "10 s into the talk the seal stirs again for a player whose night told them"
        " something: after the screen has been still a while",
        HELD_FIELD,
        HELD_FIELD + "  Timer? _nudge;\n"
        "  @override\n"
        "  void initState() {\n"
        "    super.initState();\n"
        "    _nudge = Timer(const Duration(seconds: 10), () {\n"
        "      if (mounted && widget.me.hasUnseenResults) setState(() => _stirs++);\n"
        "    });\n"
        "  }\n"
        "  @override\n"
        "  void dispose() {\n"
        "    _nudge?.cancel();\n"
        "    super.dispose();\n"
        "  }\n",
        test=SEER_UNTAUGHT,
    ),
    _talk_leak(
        "talk_own_seal_rings_by_night",
        "the player's own seal gets a thin amber ring when their night told them"
        " something: inside the part a Volatile names",
        "    final me = widget.me;\n    final least = math.max(",
        "    final me = widget.me;\n"
        "    PlayerSeal.glow = me.hasUnseenResults\n"
        "        ? me.seats.where((s) => s.id == me.playerId).firstOrNull?.name\n"
        "        : null;\n"
        "    final least = math.max(",
        Edit(
            TALK,
            "import '../../../../design_system/primitives/notice.dart';\n",
            "import '../../../../design_system/primitives/notice.dart';\n"
            "import '../../../../design_system/primitives/player_seal.dart';\n",
        ),
        Edit(
            PLAYER_SEAL,
            "  static const size = 32.0;\n",
            "  static const size = 32.0;\n  static String? glow;\n",
        ),
        Edit(
            PLAYER_SEAL,
            "  Widget build(BuildContext context) => Semantics(\n",
            "  Widget build(BuildContext context) => CustomPaint(\n"
            "    foregroundPainter: _Glow(on: name == glow),\n"
            "    child: Semantics(\n",
        ),
        Edit(
            PLAYER_SEAL,
            "    ),\n  );\n\n  Widget _disc(BuildContext context) {\n",
            "    ),\n  ),\n  );\n\n  Widget _disc(BuildContext context) {\n",
        ),
        Edit(
            PLAYER_SEAL,
            None,
            "\nclass _Glow extends CustomPainter {\n"
            "  const _Glow({required this.on});\n"
            "  final bool on;\n"
            "  @override\n"
            "  void paint(Canvas canvas, Size size) {\n"
            "    if (!on) return;\n"
            "    canvas.drawRect(\n"
            "      (Offset.zero & size).deflate(3),\n"
            "      Paint()\n"
            "        ..style = PaintingStyle.stroke\n"
            "        ..strokeWidth = 2\n"
            "        ..color = const Color(0xffffb000),\n"
            "    );\n"
            "  }\n"
            "  @override\n"
            "  bool shouldRepaint(_Glow old) => old.on != on;\n"
            "}\n",
        ),
        test=SEER_UNTAUGHT,
    ),
    Break(
        name="a_volatile_erases_the_role",
        promise="hidden-information",
        why="the comparison writes the player's own card as a name wherever it appears, so"
        " a phone that wrote its role would pass",
        edits=(
            Edit(
                SEALED_TEST,
                "    'their seat': Volatile(\n",
                "    'their card': Volatile(\n"
                "      'the card they were dealt',\n"
                "      read: () => _talkAt(_talk)?.me.dealt.displayName,\n"
                "    ),\n"
                "    'their seat': Volatile(\n",
            ),
            Edit(
                SEALED_TEST,
                "import 'package:midnight_village/design_system/layout/space.dart';\n",
                "import 'package:midnight_village/design_system/layout/space.dart';\n"
                "import 'package:midnight_village/design_system/models/role.dart';\n",
            ),
        ),
        tests=(SEER_AS_VILLAGER,),
        guards=HELPER,
    ),
    Break(
        name="a_test_walks_the_tree_per_role_by_hand",
        promise="hidden-information",
        why="a test records what the talk draws with its own walk of the widget tree over"
        " the recorded roles, as the first sealed-talk test did and missed three leaks",
        edits=(
            Edit(
                SEALED_TEST,
                "final _talks = recordedRoles('me_discussion_');\n",
                "final _talks = recordedRoles('me_discussion_');\n\n"
                "String _seen(WidgetTester tester) {\n"
                "  final out = StringBuffer();\n"
                "  tester.binding.rootElement!.visitChildren((e) => out.write(e.widget));\n"
                "  return '$out';\n"
                "}\n",
            ),
        ),
        tests=("frontend/test/helpers/contract/fixture_sources_test.dart",),
    ),
    Break(
        name="a_quiet_word_40_to_touch",
        promise="one-look",
        why='the quiet word\'s target ("Leave", "Try again", "Close") shrinks to 40, under'
        " the 48 a finger takes",
        edits=(
            Edit(
                "frontend/lib/design_system/primitives/text_action.dart",
                "  static const minTap = 48.0;\n",
                "  static const minTap = 40.0;\n",
            ),
        ),
        tests=(SWEEP_TABLE,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="a_steppers_sign_has_no_label",
        promise="one-look",
        why="03's minus and plus take a tap but say nothing to a screen reader",
        edits=(
            Edit(
                STEPPER,
                "        enabled: on,\n        label: label,\n",
                "        enabled: on,\n",
            ),
            Edit(
                STEPPER,
                "      enabled: on,\n      label: label,\n",
                "      enabled: on,\n",
            ),
        ),
        tests=(SWEEP_DECK,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="a_tap_hidden_from_the_screen_reader",
        promise="one-look",
        why="03's minus on a role card takes a finger but the screen reader is told nothing of it",
        edits=(
            Edit(
                ROLE_CARD,
                "    return Semantics(\n      button: true,\n      label: label,\n"
                "      excludeSemantics: true,\n      onTap: onTap,\n      child: Pressable(\n",
                "    return ExcludeSemantics(\n      child: Pressable(\n",
            ),
        ),
        tests=(SWEEP_DECK,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="padding_fakes_a_taps_size",
        promise="one-look",
        why="03's minus takes the finger on its disc alone, while its box and the screen"
        " reader's node stay 48",
        edits=(
            Edit(
                ROLE_CARD,
                "          onTap: onTap,\n          behavior: HitTestBehavior.opaque,\n",
                "          onTap: onTap,\n          behavior: HitTestBehavior.deferToChild,\n",
            ),
        ),
        tests=(SWEEP_DECK,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="a_small_tap_at_the_end_of_a_sheet",
        promise="one-look",
        why="a sheet's actions scroll with its body, at its end, in a row 40 high",
        edits=(
            Edit(
                SHEET,
                "              Flexible(child: SingleChildScrollView(child: child)),\n",
                "              Flexible(child: SingleChildScrollView(child: Column(\n"
                "                crossAxisAlignment: CrossAxisAlignment.stretch,\n"
                "                children: [child, SizedBox(height: 40, child: Row(children: actions))],\n"
                "              ))),\n",
            ),
            Edit(
                SHEET,
                "              if (actions.isNotEmpty) ...[\n",
                "              if (false) ...[\n",
            ),
        ),
        tests=(SWEEP_ROLE_SHEET,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="a_listed_piece_shrinks",
        promise="one-look",
        why="03's presets, listed at 44 high until their pass, shrink to 40",
        edits=(
            Edit(
                CHIPS,
                "  static const height = 44.0;\n",
                "  static const height = 40.0;\n",
            ),
        ),
        tests=(SWEEP_DECK,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="a_listed_piece_reaches_48_and_stays_listed",
        promise="one-look",
        why="03's presets reach 48 high and the reach to-do still lets them off",
        edits=(
            Edit(
                CHIPS,
                "  static const height = 44.0;\n",
                "  static const height = 48.0;\n",
            ),
        ),
        tests=("frontend/test/screen_cases/reach_not_yet_test.dart::PresetChip",),
        guards=(REACH,),
    ),
    Break(
        name="a_tap_cut_by_a_clip",
        promise="one-look",
        why="03's minus is cut to 30 by a clip round it, its own box and node still 48",
        edits=(
            Edit(
                ROLE_CARD,
                "          child: _Minus(onTap: remove, label: removeLabel),\n",
                "          child: Align(\n"
                "            alignment: Alignment.topLeft,\n"
                "            child: SizedBox.square(dimension: 30, child: ClipRect(\n"
                "              child: OverflowBox(\n"
                "                alignment: Alignment.topLeft,\n"
                "                minWidth: removeTarget, maxWidth: removeTarget,\n"
                "                minHeight: removeTarget, maxHeight: removeTarget,\n"
                "                child: _Minus(onTap: remove, label: removeLabel),\n"
                "              ),\n"
                "            )),\n"
                "          ),\n",
            ),
        ),
        tests=(SWEEP_DECK,),
        guards=(SWEEP_RUN,),
    ),
    Break(
        name="a_tap_covered_by_a_part_that_takes_the_pointer",
        promise="one-look",
        why="03's minus has a strip over its top 32 that takes the finger, its own box 48",
        edits=(
            Edit(
                ROLE_CARD,
                "          child: _Minus(onTap: remove, label: removeLabel),\n"
                "        ),\n",
                "          child: _Minus(onTap: remove, label: removeLabel),\n"
                "        ),\n"
                "        Positioned(\n"
                "          left: 0,\n"
                "          top: 0,\n"
                "          width: removeTarget,\n"
                "          height: 32,\n"
                "          child: const AbsorbPointer(),\n"
                "        ),\n",
            ),
        ),
        tests=(SWEEP_DECK,),
        guards=(SWEEP_RUN,),
    ),
)
