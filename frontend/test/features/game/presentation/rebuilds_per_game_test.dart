import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/rebuilt_for_nothing.dart';
import '../../../helpers/whole_game.dart';

/// How much the app builds again in a whole game although nothing it shows has
/// changed ([RebuiltForNothing]).
///
/// One phone's seat of the recorded six-seat game (`ws_stream/six_seats`) is
/// played through the real shell: every event its socket got and every tap it
/// made. `rebuild_budget.json` says how many parts each moment may build for
/// nothing. More fails: some part listens to more than it shows (watch it with
/// `select`, where it is shown). Far fewer asks for the budget to be lowered, so
/// it only ever goes down. It counts; no clock.
void main() {
  final budgetFile = File(
    'test/features/game/presentation/rebuild_budget.json',
  );

  testWidgets('a game builds no more for nothing than rebuild_budget.json '
      'says', (tester) async {
    final count = RebuiltForNothing()..start();
    addTearDown(count.stop);
    final game = await WholeGame.open(tester);
    count.take(); // the first build of everything
    // Moment -> parts built for nothing in it.
    final nothing = <String, int>{};
    await game.play((moment) async {
      nothing[moment] = (nothing[moment] ?? 0) + count.take().nothing;
    });
    count.stop();
    await game.setup.close(tester);

    if (Platform.environment['UPDATE_REBUILD_BUDGET'] != null) {
      budgetFile.writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(nothing)}\n',
      );
      return;
    }
    const again =
        'If that is right, write it anew with UPDATE_REBUILD_BUDGET=1 and '
        'review the diff of rebuild_budget.json.';
    final budget = (jsonDecode(budgetFile.readAsStringSync()) as Map)
        .cast<String, int>();
    expect(
      nothing.keys,
      budget.keys,
      reason: 'The game has other moments. $again',
    );
    final asked = count.askedBy.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final who = [
      for (final e in asked.take(6)) '${e.key} ${e.value}',
    ].join(', ');
    for (final MapEntry(key: moment, value: most) in budget.entries) {
      final n = nothing[moment]!;
      expect(
        n,
        lessThanOrEqualTo(most * 1.05 + 5),
        reason:
            '$moment. Who asked, in the whole game: $who. '
            '$again',
      );
      expect(
        n,
        greaterThanOrEqualTo(most * 0.8 - 20),
        reason: '$moment builds less now, so the budget goes down. $again',
      );
    }
  });
}
