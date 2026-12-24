// "My night" teaches its hold by doing it (first-time play spec, 08): its flap
// swings open, seal and all, and falls shut, also with reduce motion, where a
// tap that did nothing would teach nothing.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/you_seal.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/pump_skinned.dart';

void main() {
  for (final (low, still) in [(false, false), (true, false), (false, true)]) {
    testWidgets('a stir opens the flap and shuts it (low: $low, reduce motion: '
        '$still)', (tester) async {
      Future<void> stirred(int stir) => pumpSkinned(
        tester,
        MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: DressScope(
            dress: Dress.paper,
            child: SealedNote(
              label: 'My night',
              token: null,
              stir: stir,
              low: low,
            ),
          ),
        ),
      );
      await stirred(0);
      final shut = tester.getRect(find.byType(YouSeal));
      final note = tester.getRect(find.byType(SealedNote));

      await stirred(1);
      await tester.pump();
      await tester.pump(SealedNote.opens + SealedNote.stands ~/ 2);
      expect(find.byType(YouSeal), findsNothing, reason: 'open, seen inside');
      expect(tester.getRect(find.byType(SealedNote)), note);

      await tester.pump(SealedNote.stirTime);
      expect(tester.getRect(find.byType(YouSeal)), shut);
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('a tap while the flap falls opens it from where it is', (
    tester,
  ) async {
    Future<void> stirred(int stir) => pumpSkinned(
      tester,
      DressScope(
        dress: Dress.paper,
        child: SealedNote(label: 'My night', token: null, stir: stir),
      ),
    );
    double seal() => tester.getCenter(find.byType(YouSeal)).dy;
    await stirred(0);
    final shut = seal();
    await stirred(1);
    await tester.pump();
    await tester.pump(SealedNote.stirTime - const Duration(milliseconds: 60));
    final falling = seal();
    expect(falling, lessThan(shut));
    await stirred(2);
    await tester.pump();
    expect(seal(), moreOrLessEquals(falling, epsilon: 0.5));
    await tester.pumpAndSettle();
    expect(seal(), shut);
  });
}
