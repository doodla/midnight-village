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

/// Who starts the next game, on a slip in a guest's foot. It keeps the room of
/// the longest of [names], whoever [host] is, so nothing round it moves when
/// another player becomes the host, or while it says nothing ([host] null).
class NextHostSlip extends StatelessWidget {
  const NextHostSlip({
    super.key,
    required this.names,
    required this.host,
    this.width,
  });

  /// Every player it may come to name.
  final List<String> names;
  final String? host;

  /// How wide its paper is; null: as its words are, at the end of its row.
  final double? width;

  static String _said(String name) =>
      EndCopy.hostDealsNext.fill({'host': name});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: IndexedStack(
      alignment: AlignmentDirectional.centerEnd,
      sizing: width == null ? StackFit.loose : StackFit.passthrough,
      index: host == null ? null : names.length - 1,
      children: [
        for (final name in [...names.where((n) => n != host), ?host])
          PaperSlip(
            label: _said(name),
            pinned: false,
            small: true,
            maxLines: 2,
          ),
      ],
    ),
  );

  /// How wide it is between "Leave" and "Play again" on a foot [width] across,
  /// its words on two lines; null where the three do not fit whole for every
  /// one of [names].
  static double? between(EndWords set, List<String> names, double width) {
    final type = set.type;
    double twoLines(String name) {
      final words = _said(name).split(' ');
      return [
        for (var k = 1; k < words.length; k++)
          math.max(
            set.width(type.nameSmall, words.take(k).join(' ')),
            set.width(type.nameSmall, words.skip(k).join(' ')),
          ),
      ].reduce(math.min);
    }

    final slip =
        (names.map(twoLines).reduce(math.max) + 2 * Space.md).ceilToDouble() +
        1;
    final leave =
        set.width(type.name, EndCopy.leave) + Space.md + PaperScrap.busyRoom;
    final label = ButtonSize.large.label(type);
    final again =
        [
          for (final words in [EndCopy.playAgain, EndCopy.againTag])
            set.width(label, words),
        ].reduce(math.max) +
        2 * Space.xl;
    return leave + slip + again + 2 * Space.sm <= width ? slip : null;
  }
}
