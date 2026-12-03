import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_screens/screen_catalogue.dart';
import '../helpers/reach.dart';
import '../helpers/screen_sweep.dart';
import 'reach_not_yet.dart';

// Each piece on the reach to-do (reach_not_yet.dart) is the size it is listed
// at, today, on the state it names: smallest over every phone and text size
// the sweep turns it through. The sweep fails it anywhere it is smaller; this
// fails an entry that is out of date, and one whose piece reached 48 (it
// comes off the list).

void main() {
  for (final MapEntry(key: piece, value: entry) in reachNotYet.entries) {
    testWidgets('$piece takes a finger at its listed size on ${entry.state}', (
      tester,
    ) async {
      final state = screenCatalogue.firstWhere((e) => e.id == entry.state);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = sweepSizes.last;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final semantics = tester.ensureSemantics();
      await state.build!(tester);
      for (var i = 0; i < (state.frames ?? 10); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      Size? least;
      for (final scale in sweepScales) {
        for (final size in sweepSizes) {
          tester.view.physicalSize = size;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          for (final r in reaches(tester)) {
            if (r.listed != piece) continue;
            final s = fingerSized(r.hit);
            least = least == null
                ? s
                : Size(
                    math.min(least.width, s.width),
                    math.min(least.height, s.height),
                  );
          }
        }
      }
      semantics.dispose();
      expect(
        least,
        isNotNull,
        reason:
            '${entry.state} shows no $piece: name a state that does in '
            'reach_not_yet.dart, or take it off',
      );
      final reached = least!.width >= fingerSide && least.height >= fingerSide;
      expect(
        least,
        entry.size,
        reason: reached
            ? '$piece is 48 to touch now: take it off reach_not_yet.dart'
            : '$piece takes a finger at ${least.width.toInt()}x'
                  '${least.height.toInt()} at its smallest on ${entry.state}, '
                  'not the ${entry.size.width.toInt()}x'
                  '${entry.size.height.toInt()} reach_not_yet.dart says: '
                  'write its size today',
      );
    });
  }
}
