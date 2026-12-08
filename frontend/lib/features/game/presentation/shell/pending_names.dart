import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/primitives/fit_line.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';

/// Who the look (04), the talk (08) or the vote (09) still waits on, by name,
/// the same on every phone (`/me/`'s `progress.pending`, kept current by the
/// `progress` event): one quiet line on the ground under the count, "Waiting
/// for you, Ben and Cleo", this phone's own player said as "you", first.
/// Names drop off as each is done; it says nothing of what anyone chose.
/// Nothing when nobody is pending, or the server did not say (the count
/// stands alone). A long list is set smaller to keep to
/// [lines] lines, never under the reading floor, and never cut: past the
/// floor it takes more lines.
class PendingNames extends StatelessWidget {
  const PendingNames(this.me, {super.key});

  final GameMe me;

  /// The lines the names keep to while they can.
  static const lines = 3;

  /// Whether [me] has anyone to name.
  static bool shows(GameMe me) => me.progress?.pending?.isNotEmpty ?? false;

  @override
  Widget build(BuildContext context) {
    final pending = me.progress?.pending ?? const <int>[];
    if (pending.isEmpty) return const SizedBox.shrink();
    final waiting = pending.toSet();
    final others = [
      for (final seat in me.seats)
        if (seat.id != me.playerId && waiting.contains(seat.id)) seat.name,
    ];
    return FitWords(
      CommonCopy.waitingOn(others, you: waiting.contains(me.playerId)),
      style: context.skin.typography.body.copyWith(color: context.ground.text),
      textAlign: TextAlign.center,
      maxLines: lines,
    );
  }
}
