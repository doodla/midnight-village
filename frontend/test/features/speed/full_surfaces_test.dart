// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/speed/speed_pages.dart';
import 'package:midnight_village/features/speed/speed_run.dart';
import 'package:midnight_village/features/speed/speed_scope.dart';
import 'package:midnight_village/features/speed/speed_script.dart';

import '../../helpers/full_surfaces.dart';
import 'speed_pump.dart';

/// Small things fade on small surfaces. In a browser an opacity layer can take
/// a surface as large as whatever cuts it: the whole screen, where nothing
/// does. The recorded game is played once, and in each of its moments the
/// screen-sized ones in one picture are counted, and the small ones looked at
/// for what their own clip cuts off.

/// The most there may be in one picture of a moment. What is left is as large
/// as the screen itself: two screens changing places, and the board's light
/// coming on. A number here only ever goes down.
const _most = {
  _rest: 0,
  'deal': 2,
  'card': 0,
  'nightfall': 2,
  'dawn': 2,
  'scroll': 0,
  'drag': 0,
  'choice': 0,
  'vote': 0,
  'change': 0,
  'reveal': 4,
  'board': 0,
};

/// Between two moments.
const _rest = 'at rest';

/// The pictures of a fade that are looked at for what it cuts off.
const _looksAt = {0, 5, 12};

const _instead =
    'Fade a small thing with SmallFade (lib/design_system/feel/'
    'small_fade.dart), not with Opacity, AnimatedOpacity or FadeTransition: '
    'nothing holds those to the size of what they fade, and a browser can take '
    'a surface as large as the screen for each.';

void main() {
  testWidgets('no small thing fades on a surface of the whole screen, and '
      'none is cut by its own', (tester) async {
    asAPhone(tester);
    await storeInMemory();
    final most = <String, List<FadeSurface>>{};
    final times = <String, int>{};
    final drawn = <(String, ui.Image)>[];
    final run = speedRun(
      tester,
      onPicture: (named) {
        final moment = named.isEmpty ? _rest : named;
        final fades = fadeSurfaces(tester);
        final full = [
          for (final fade in fades)
            if (fade.isFull) fade,
        ];
        if (full.length > (most[moment]?.length ?? -1)) most[moment] = full;
        for (final fade in fades) {
          if (fade.cut == null || fade.isFull) continue;
          final key = '$moment: ${fade.owner}';
          final time = times.update(key, (n) => n + 1, ifAbsent: () => 0);
          if (_looksAt.contains(time)) drawn.add((key, uncut(fade)));
        }
      },
    );
    // The shadows as a phone draws them; put back before the binding looks.
    debugDisableShadows = false;
    try {
      await tester.pumpWidget(SpeedApp(run: run));
      final over = run.start();
      await pumpSpeedUntil(
        tester,
        () => run.value is SpeedDone || run.value is SpeedBroken,
      );
      await over;
    } finally {
      debugDisableShadows = true;
    }
    if (run.value case SpeedBroken(:final halt)) fail('$halt');

    expect(most.keys, containsAll(Moment.values.map((m) => m.name)));
    final over = [
      for (final MapEntry(key: moment, value: full) in most.entries)
        if (full.length > _most[moment]!)
          'In "$moment" ${full.length} fades in one picture take the whole '
              'screen, and ${_most[moment]} may:\n'
              '${[for (final fade in full) '  ${fade.owner}'].join('\n')}',
    ];
    expect(over, isEmpty, reason: '${over.join('\n')}\n$_instead');

    final cut = <String>{};
    await tester.runAsync(() async {
      for (final (key, image) in drawn) {
        final past = await reachPast(image);
        if (past > 0) cut.add('$key: $past more');
      }
    });
    expect(drawn, isNotEmpty);
    expect(
      cut,
      isEmpty,
      reason: 'A fade cuts off what it draws: give it more room (`room`).',
    );
    for (final MapEntry(key: m, value: full) in most.entries) {
      debugPrint('DEBUG $m ${full.length} ${[for (final f in full) f.owner]}');
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
