# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""More of the app's deliberate breaks (tool/prove_guards.py; breaks_app.py is at its line
limit and ends with these): what a phone draws before a hold tells nothing of the night."""

from breaks_kit import Break, Edit

TALK = "frontend/lib/features/game/presentation/shell/talk_screen.dart"
SEALED_TEST = "frontend/test/features/game/presentation/talk_opens_sealed_test.dart"
# One role that woke against the one that slept, the hold learned (same_for_every_role.dart).
SEER_AS_VILLAGER = (
    f"{SEALED_TEST}::08 before a hold, the hold learned: me_discussion_choose_seer draws as"
    " me_discussion_choose_villager, every frame"
)
HELPER = (
    "frontend/test/helpers/same_for_every_role.dart",
    "frontend/test/helpers/same_for_every_role_compare.dart",
    "frontend/test/helpers/same_for_every_role_frames.dart",
)
NOTE_GAP = (
    "                  Center(child: _note(me, pressed: _held)),\n"
    "                  const SizedBox(height: Space.md),\n"
)


NOTE = "frontend/lib/design_system/primitives/sealed_note.dart"
NOTE_AT = "                  Center(child: _note(me, pressed: _held)),\n"


def _talk_leak(name: str, why: str, old: str, new: str, *more: Edit) -> Break:
    return Break(
        name=name,
        promise="hidden-information",
        why=why,
        edits=(Edit(TALK, old, new), *more),
        tests=(SEER_AS_VILLAGER,),
        guards=HELPER,
    )


ROLE_ALIKE: tuple[Break, ...] = (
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
        "    final me = widget.me;\n    return ScreenFrame(",
        "    final me = widget.me;\n"
        "    if (me.hasUnseenResults) HapticFeedback.heavyImpact();\n"
        "    return ScreenFrame(",
        Edit(
            TALK,
            "import 'package:flutter/material.dart';\n",
            "import 'package:flutter/material.dart';\nimport 'package:flutter/services.dart';\n",
        ),
    ),
    _talk_leak(
        "talk_headline_by_night",
        'the clock\'s title says "You woke." for a player whose night told them something:'
        " inside the clock, which once was excused whole",
        "topSlot: ClockBanner(title: TalkCopy.headline,",
        "topSlot: ClockBanner(title: me.hasUnseenResults ? 'You woke.' : TalkCopy.headline,",
    ),
    _talk_leak(
        "talk_board_by_night",
        "the board leaves the seal off the player's own tag when their night told them"
        " something: inside the square, which once was excused whole",
        "                            you: me.playerId,\n",
        "                            you: me.hasUnseenResults ? -1 : me.playerId,\n",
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
            "      onTryAgain: () => unawaited(_notifier.retry(OutboxLane.ready)),\n    );\n",
            "      onTryAgain: () => unawaited(_notifier.retry(OutboxLane.ready)),\n    ));\n",
        ),
    ),
    Break(
        name="a_volatile_erases_the_role",
        promise="hidden-information",
        why="the comparison writes the player's own card as a name wherever it appears, so"
        " a phone that wrote its role would pass",
        edits=(
            Edit(
                SEALED_TEST,
                "    'd of n': Volatile(\n",
                "    'their card': Volatile(\n"
                "      'the card they were dealt',\n"
                "      read: () => _talkAt(_talk)?.me.dealt.displayName,\n"
                "    ),\n"
                "    'd of n': Volatile(\n",
            ),
            Edit(
                SEALED_TEST,
                "import 'package:midnight_village/design_system/copy/copy.dart';\n",
                "import 'package:midnight_village/design_system/copy/copy.dart';\n"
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
)
