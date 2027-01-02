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
  'vote': (half: 110, any: 120),
  'change': (half: 110, any: 130),
  'reveal': (half: 15, any: 115),
};

void main() {
  testWidgets('a game of ten draws few shapes while something moves', (
    tester,
  ) async {
    final seen = await _play(tester, const Size(411, 914), 2.625);
    final wrong = [
      for (final MapEntry(key: moment, value: most) in _most.entries)
        ?_tooMany(moment, seen[moment] ?? const [], most, 2.625),
    ];
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  testWidgets('a large phone at density 3 has room for every paper', (
    tester,
  ) async {
    // The fullest is the nightfall.
    final seen = await _play(tester, const Size(430, 932), 3, last: 'dawn');
    for (final moment in const ['card', 'nightfall', 'dawn']) {
      expect(seen[moment]?.length ?? 0, greaterThan(9), reason: moment);
    }
    final refused = {
      for (final MapEntry(key: moment, value: pictures) in seen.entries)
        for (final line in _refused(pictures, 3)) '$moment:$line',
    };
    expect(refused, isEmpty, reason: refused.take(20).join('\n'));
  });
}

/// The shapes of each picture of each moment, from the deal to the [last].
Future<Map<String, List<List<Shapes>>>> _play(
  WidgetTester tester,
  Size size,
  double ratio, {
  String last = 'reveal',
}) async {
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
  asAPhone(tester, size, ratio);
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
    () => over() || seen.containsKey(last) && now != last,
  );
  // A run breaks itself off when its tab is hidden.
  run.didChangeAppLifecycleState(AppLifecycleState.hidden);
  await pumpSpeedUntil(tester, over);
  await ended;
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  return seen;
}

/// The papers drawn as shapes for want of room, each with why.
Set<String> _refused(List<List<Shapes>> pictures, double ratio) => {
  for (final picture in pictures)
    for (final part in picture)
      if (part.noRoom(ratio) case final why?)
        '  ${part.owner}, ${part.size}: $why',
};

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
  final refused = _refused(pictures, ratio);
  debugPrint('$moment: $half shapes in half its pictures, $any in one');
  if (half <= most.half && any <= most.any && refused.isEmpty) return null;
  final parts = <String, ({int boxes, int shapes})>{};
  for (final part in sorted.last.where((part) => part.count > 0)) {
    final owner =
        '${part.owner}'
        '${part.refused == false ? ' (a paper on its way)' : ''}';
    final was = parts[owner] ?? (boxes: 0, shapes: 0);
    parts[owner] = (boxes: was.boxes + 1, shapes: was.shapes + part.count);
  }
  final fullest = parts.entries.toList()
    ..sort((a, b) => b.value.shapes - a.value.shapes);
  return [
    '$moment draws $half shapes in half its pictures (at most ${most.half}) '
        'and $any in one (at most ${most.any}).',
    if (refused.isNotEmpty)
      'Papers drawn as shapes for want of room (`PaperSurface.limit`):',
    ...refused.take(20),
    'Most of the fullest picture:',
    for (final MapEntry(key: owner, value: (:boxes, :shapes)) in fullest.take(
      12,
    ))
      '  $shapes in $boxes: $owner',
  ].join('\n');
}
