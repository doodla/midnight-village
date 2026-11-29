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
HELPER = ("frontend/test/helpers/same_for_every_role.dart",)
NOTE_GAP = (
    "                  Center(child: _note(me, pressed: _held)),\n"
    "                  const SizedBox(height: Space.md),\n"
)


def _talk_leak(name: str, why: str, old: str, new: str) -> Break:
    return Break(
        name=name,
        promise="hidden-information",
        why=why,
        edits=(Edit(TALK, old, new),),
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
