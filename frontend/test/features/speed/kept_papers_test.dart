// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/paper_surface.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';

import '../../helpers/drawn_shapes.dart';
import 'speed_pump.dart';

/// In the browser every shape on the screen is drawn again in every picture of
/// a movement, so a torn paper is kept as a picture of its own. This plays the
/// recorded game of ten as a browser draws it and counts what is left.

/// The most shapes half of a movement's pictures may have, and the most any
/// may have.
const _most = {
  'card': (half: 98, any: 110),
  'nightfall': (half: 10, any: 95),
  'dawn': (half: 30, any: 125),
};

void main() {
  testWidgets('a game of ten draws few shapes while something moves', (
    tester,
  ) async {
    final (limit, whole) = (PaperSurface.limit, DeckleBorder.whole);
    final drawn = DrawnShapes.ensureInitialized();
    addTearDown(() {
      drawn.stop();
      DeckleBorder.whole = whole;
      PaperSurface.limit = limit;
      PaperSurface.enabled = false;
    });
    DeckleBorder.whole = true;
    PaperSurface.enabled = true;
    PaperSurface.limit = PaperSurface.limitFor(8);
    asAPhone(tester);
    await storeInMemory();

    final seen = <String, List<List<Shapes>>>{};
    var now = '';
    final run = speedRun(
      tester,
      onPicture: (moment) => (seen[now = moment] ??= []).add(drawn.onScreen()),
    );
    bool over() => run.value is SpeedBroken || run.value is SpeedDone;
    drawn.start();
    await tester.pumpWidget(SpeedApp(run: run));
    final ended = run.start();
    await pumpSpeedUntil(
      tester,
      () => over() || seen.containsKey('dawn') && now != 'dawn',
    );
    // A run breaks itself off when its tab is hidden.
    run.didChangeAppLifecycleState(AppLifecycleState.hidden);
    await pumpSpeedUntil(tester, over);
    await ended;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));

    final wrong = [
      for (final MapEntry(key: moment, value: most) in _most.entries)
        ?_tooMany(moment, seen[moment] ?? const [], most, 2.625),
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });
}

int _count(List<Shapes> picture) =>
    picture.fold(0, (sum, part) => sum + part.count);

String? _tooMany(
  String moment,
  List<List<Shapes>> pictures,
  ({int half, int any}) most,
  double ratio,
) {
  if (pictures.length < 10) return '$moment: only ${pictures.length} pictures';
  final sorted = [...pictures]..sort((a, b) => _count(a) - _count(b));
  final half = _count(sorted[sorted.length ~/ 2]);
  final any = _count(sorted.last);
  final refused = {
    for (final picture in pictures)
      for (final part in picture)
        if (part.noRoom(ratio) case final why?)
          '  ${part.owner}, ${part.size}: $why',
  };
  debugPrint('$moment: $half shapes in half its pictures, $any in one');
  if (half <= most.half && any <= most.any && refused.isEmpty) return null;
  final parts = [
    for (final part in sorted.last)
      if (part.count > 0)
        (
          part.count,
          '  ${part.count}: ${part.owner}'
              '${part.refused == false ? ' (a paper on its way)' : ''}',
        ),
  ]..sort((a, b) => b.$1 - a.$1);
  return [
    '$moment draws $half shapes in half its pictures (at most ${most.half}) '
        'and $any in one (at most ${most.any}).',
    if (refused.isNotEmpty)
      'Papers drawn as shapes for want of room (`PaperSurface.limit`):',
    ...refused.take(20),
    'Most of the fullest picture:',
    for (final (_, line) in parts.take(12)) line,
  ].join('\n');
}
