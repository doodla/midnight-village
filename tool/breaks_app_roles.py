"""The app's recorded breaks of what a phone draws before a hold (tool/prove_guards.py;
part of breaks_app.APP): nothing 08 draws, says or buzzes tells what the night did."""

from breaks_kit import Break, Edit

TALK = "frontend/lib/features/game/presentation/shell/talk_screen.dart"
SEALED_TEST = "frontend/test/features/game/presentation/talk_opens_sealed_all.dart"
SEALED_RUN = SEALED_TEST.replace("_all.dart", "_run.dart")  # what it runs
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
NAME_TAG = "frontend/lib/design_system/primitives/name_tag.dart"
MY_NIGHT = "frontend/lib/features/game/presentation/shell/talk_my_night.dart"
STIRS = "  late final _stirs = _learned || widget.card != null ? 0 : 1;\n"
NOTE_GAP = (
    "                              SizedBox(height: _underNote(low, slim: slim)),\n"
)


NOTE = "frontend/lib/design_system/primitives/sealed_note.dart"
NOTE_AT = (
    "                              _note(me, pressed: _held, low: low, slim: slim),\n"
)


def _talk_leak(
    name: str,
    why: str,
    old: str,
    new: str,
    *more: Edit,
    at: str = TALK,
    test: str = SEER_AS_VILLAGER,
) -> Break:
    return Break(
        name=name,
        why=why,
        edits=(Edit(at, old, new), *more),
        tests=(test,),
    )


WAITING = "frontend/lib/features/game/presentation/shell/waiting_tags.dart"
OWN_TAG = "                state: Waiting.stateOf(me, seat.id),\n"


def _tag_leak(
    name: str, why: str, new: str, *more: Edit, test: str = SEER_AS_VILLAGER
) -> Break:
    return Break(
        name=name,
        why=why,
        edits=(Edit(WAITING, OWN_TAG, new), *more),
        tests=(test,),
    )


FIRST_TAP = f"{SEALED_TEST}::me_discussion_choose_{{}}: the first tap on My night shows it, taught or not"
TAP = "    if (_tapped || _putAway) return;\n"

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
            "_underNote(low, slim: slim)",
            "_underNote(low, slim: slim) + (me.hasUnseenResults ? 6 : 0)",
        ),
    ),
    _talk_leak(
        "talk_note_low_by_night",
        "the lower note is drawn for a player whose night told them something, whatever the room",
        "          final low = layout.low;\n",
        "          final low = me.hasUnseenResults || layout.low;\n",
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
    _talk_leak(
        "talk_flap_painted_by_night",
        "the note's flap is painted in another colour for a player whose night told them"
        " something: a painter's field, which no widget says (the pixels show it)",
        "            stir: _stirs,\n",
        "            stir: _stirs,\n            woke: me.hasUnseenResults,\n",
        Edit(
            NOTE,
            "    this.slim = false,\n  });",
            "    this.slim = false,\n    this.woke = false,\n  });\n  final bool woke;",
        ),
        Edit(
            NOTE,
            "                          face: face,\n                          inside: inside,\n",
            "                          face: widget.woke ? fold : face,\n"
            "                          inside: inside,\n",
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
        "                      child: _note(me, pressed: _held, low: low, slim: slim),\n"
        "                    ),\n"
        "                  ),\n",
    ),
    _talk_leak(
        "talk_tap_opens_by_night",
        "a tap on the note shows My night only to a player whose night told them something",
        TAP,
        TAP.replace(")", " || !widget.me.hasUnseenResults)"),
        at=MY_NIGHT,
        test=FIRST_TAP.format("villager"),
    ),
    _talk_leak(
        "talk_note_selected_by_night",
        'a screen reader says "selected" on the note for a player whose night told them'
        " something",
        NOTE_AT,
        "                  Center(\n"
        "                    child: Semantics(\n"
        "                      selected: me.hasUnseenResults,\n"
        "                      child: _note(me, pressed: _held, low: low, slim: slim),\n"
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
        "the board draws the player's own tag plain, no hourglass, while they are still to go"
        " when their night told them something: on the tags, where the square once was"
        " excused whole",
        "                  state: seat.id == me.playerId && me.hasUnseenResults\n"
        "                      ? TagState.plain\n"
        "                      : Waiting.stateOf(me, seat.id),\n",
    ),
    _talk_leak(
        "talk_screen_tinted_by_night",
        "the talk is tinted red around its view for a player whose night told them something:"
        " outside the part a comparison once watched",
        "    return TalkView(\n      me: me,\n      tap: tap,",
        "    return ColoredBox(\n"
        "      color: me.hasUnseenResults ? const Color(0xffff0000) : const Color(0x00000000),\n"
        "      child: TalkView(\n      me: me,\n      tap: tap,",
        Edit(
            TALK,
            "      onMyNightSeen: () => unawaited(_notifier.acknowledgeNightResults()),\n    );\n",
            "      onMyNightSeen: () => unawaited(_notifier.acknowledgeNightResults()),\n    ));\n",
        ),
    ),
    _tag_leak(
        "talk_board_for_a_copied_sleeper",
        "the board draws plain the own tag of a Doppelganger who copied a sleeper:"
        " a role alone at its table, once compared only across tables",
        "                  state:\n"
        "                      seat.id == me.playerId &&\n"
        "                          me.dealt == RoleId.doppelganger &&\n"
        "                          me.nightResultCount == 1\n"
        "                      ? TagState.plain\n"
        "                      : Waiting.stateOf(me, seat.id),\n",
        Edit(
            WAITING,
            "import '../../../../design_system/layout/space.dart';\n",
            "import '../../../../design_system/layout/space.dart';\n"
            "import '../../../../design_system/models/role.dart';\n",
        ),
        test=DOPPELGANGER_HUNTER,
    ),
    _talk_leak(
        "talk_untaught_tap_by_night",
        "before My night was ever opened, a tap on the note shows it only to a player whose"
        " night told them nothing",
        TAP,
        TAP.replace(
            ")",
            " || !ref.read(learnedCuesProvider).contains(Cue.myNight) &&"
            " widget.me.hasUnseenResults)",
        ),
        at=MY_NIGHT,
        test=FIRST_TAP.format("seer"),
    ),
    _talk_leak(
        "talk_nudges_late_by_night",
        "10 s into the talk the seal stirs again for a player whose night told them"
        " something: after the screen has been still a while",
        STIRS,
        STIRS.replace("final", "var") + "  Timer? _nudge;\n"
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
        "talk_own_tag_rings_by_night",
        "the player's own tag gets a thin amber ring when their night told them"
        " something: inside the part a Volatile names",
        "    final me = widget.me;\n    final least = math.max(",
        "    final me = widget.me;\n"
        "    NameTag.glow = me.hasUnseenResults\n"
        "        ? me.seats.where((s) => s.id == me.playerId).firstOrNull?.name\n"
        "        : null;\n"
        "    final least = math.max(",
        Edit(
            TALK,
            "import '../../../../design_system/primitives/night_rail.dart';\n",
            "import '../../../../design_system/primitives/name_tag.dart';\n"
            "import '../../../../design_system/primitives/night_rail.dart';\n",
        ),
        Edit(
            NAME_TAG,
            "  static const _tall = 2.05;\n",
            "  static const _tall = 2.05;\n  static String? glow;\n",
        ),
        Edit(
            NAME_TAG,
            "      child: MediaQuery.withNoTextScaling(\n        child: !paper\n",
            "      child: MediaQuery.withNoTextScaling(\n"
            "        child: CustomPaint(\n"
            "        foregroundPainter: _Glow(on: name == glow),\n"
            "        child: !paper\n",
        ),
        Edit(
            NAME_TAG,
            "                child: content,\n              ),\n      ),\n    );\n  }\n",
            "                child: content,\n              ),\n        ),\n      ),\n    );\n  }\n",
        ),
        Edit(
            NAME_TAG,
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
        why="the comparison writes the player's own card as a name wherever it appears, so"
        " a phone that wrote its role would pass",
        edits=(
            Edit(
                SEALED_RUN,
                "    'their seat': Volatile(\n",
                "    'their card': Volatile(\n"
                "      'the card they were dealt',\n"
                "      read: () => _talkAt(_talk)?.me.dealt.displayName,\n"
                "    ),\n"
                "    'their seat': Volatile(\n",
            ),
            Edit(
                SEALED_RUN,
                "import 'package:midnight_village/design_system/layout/space.dart';\n",
                "import 'package:midnight_village/design_system/layout/space.dart';\n"
                "import 'package:midnight_village/design_system/models/role.dart';\n",
            ),
        ),
        tests=(SEER_AS_VILLAGER,),
    ),
    Break(
        name="a_test_walks_the_tree_per_role_by_hand",
        why="a test records what the talk draws with its own walk of the widget tree over"
        " the recorded roles, as the first sealed-talk test did and missed three leaks",
        edits=(
            Edit(
                SEALED_RUN,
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
)
