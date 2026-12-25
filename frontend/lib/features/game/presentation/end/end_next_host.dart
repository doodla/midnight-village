import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/paper_scrap.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../domain/game_outcome.dart';
import 'end_words.dart';

/// Everyone at the table of [outcome] but [viewerId]: who may come to host on
/// a guest's phone.
List<String> nextHostsOf(GameOutcome outcome, int viewerId) => [
  for (final s in outcome.seats)
    if (s.id != viewerId) s.name,
];

/// Every line that may say the host has played again, one for each of [names]:
/// the banner keeps the room of the tallest.
Iterable<String> newGameLines(Set<String> names) =>
    names.map((name) => StoryCopy.newGame.fillIn([name]));

/// What the slip says to a guest who has not pressed "Play again": the first
/// of these that fits its place. A long name on a small phone leaves no room to
/// ask, and the board gives up no height for it.
enum SlipWords { asks, asksShort, says }

/// Whether they are in and who starts the next game, on a slip in a guest's
/// foot. It keeps the room of the longest of [names], whoever [host] is, so
/// nothing round it moves when another player becomes the host, or while it
/// says nothing ([host] null).
class NextHostSlip extends StatelessWidget {
  const NextHostSlip({
    super.key,
    required this.names,
    required this.host,
    required this.marked,
    this.words = SlipWords.says,
    this.width,
  });

  /// Every player it may come to name.
  final List<String> names;
  final String? host;

  /// This guest has pressed "Play again": it no longer asks.
  final bool marked;

  /// What it says until this guest has pressed.
  final SlipWords words;

  /// How wide its paper is; null: as its words are, at the end of its row.
  final double? width;

  static String _said(String name, SlipWords words) => (switch (words) {
    SlipWords.asks => EndCopy.areYouIn,
    SlipWords.asksShort => EndCopy.areYouInShort,
    SlipWords.says => EndCopy.hostDealsNext,
  }).fill({'host': name});

  /// [said] on two lines, broken where that is narrowest.
  static String _broken(EndWords set, String said) {
    if (said.contains('\n')) return said;
    double wide(String line) => set.width(set.type.nameSmall, line);
    final words = said.split(' ');
    final tries = [
      for (var k = 1; k < words.length; k++)
        '${words.take(k).join(' ')}\n${words.skip(k).join(' ')}',
    ];
    double widest(String lines) => lines.split('\n').map(wide).reduce(math.max);
    return tries.reduce((a, b) => widest(b) < widest(a) ? b : a);
  }

  @override
  Widget build(BuildContext context) {
    final set = EndWords.of(context);
    String lines(String said) => width == null ? said : _broken(set, said);
    // It is no control: a touch goes to the page under it.
    return IgnorePointer(
      child: SizedBox(
        width: width,
        child: IndexedStack(
          alignment: AlignmentDirectional.centerEnd,
          sizing: width == null ? StackFit.loose : StackFit.passthrough,
          index: host == null ? null : 2 * names.length - 1,
          children: [
            for (final now in [false, true])
              for (final name in [...names.where((n) => n != host), ?host])
                PaperSlip(
                  label: lines(
                    _said(name, now == marked ? SlipWords.says : words),
                  ),
                  pinned: false,
                  small: true,
                  maxLines: 2,
                ),
          ],
        ),
      ),
    );
  }

  /// How wide it is between "Leave" and "Play again" on a foot [width] across,
  /// its words on two lines, and which words fit there; null where the three
  /// do not fit whole for every one of [names].
  static ({double width, SlipWords words})? between(
    EndWords set,
    List<String> names,
    double width,
  ) {
    final type = set.type;
    double twoLines(String name, SlipWords said) => [
      for (final words in {said, SlipWords.says})
        for (final line in _broken(set, _said(name, words)).split('\n'))
          set.width(type.nameSmall, line),
    ].reduce(math.max);

    final leave =
        set.width(type.name, EndCopy.leave) + Space.md + PaperScrap.busyRoom;
    final label = ButtonSize.large.label(type);
    final again =
        [
          for (final words in [EndCopy.playAgain, EndCopy.againTag])
            set.width(label, words),
        ].reduce(math.max) +
        2 * Space.xl;
    for (final said in SlipWords.values) {
      final words = names.map((n) => twoLines(n, said)).reduce(math.max);
      final slip = (words + 2 * Space.md).ceilToDouble() + 1;
      if (leave + slip + again + 2 * Space.sm <= width) {
        return (width: slip, words: said);
      }
    }
    return null;
  }
}
