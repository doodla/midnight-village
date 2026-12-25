// Two fingers on one card, at every order of lifting: what the card does, said
// in one line each. It asks; it does not judge.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Size;
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../helpers/pump_skinned.dart';

void main() {
  for (final inPlace in [true, false]) {
    for (final firstLiftsAt in [20, 60, 100, 200]) {
      testWidgets('two fingers, inPlace $inPlace, first lifts at $firstLiftsAt', (
        tester,
      ) async {
        var taps = 0;
        final said = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: skinTheme(skinsUnderTest.values.first),
            builder: (_, child) =>
                GroundScope(ground: GroundKind.night, child: child!),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: HoldToReveal(
                  target: 'You',
                  face: FaceContent.roleText(RoleId.seer),
                  inPlace: inPlace,
                  cover: GestureDetector(
                    onTap: () => taps++,
                    child: const SizedBox.square(
                      dimension: 200,
                      child: Text('down'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        var now = const Duration(minutes: 1);
        Future<void> wait(int ms) async {
          for (var i = 0; i < ms; i += 20) {
            await tester.pump(const Duration(milliseconds: 20));
            now += const Duration(milliseconds: 20);
          }
          final e = tester.takeException();
          if (e != null) {
            said.add('ERROR ${'$e'.split('\n').first}'.substring(0, 60));
          }
        }

        bool up() => find.byType(HeldFace).evaluate().isNotEmpty;
        final c = tester.getCenter(find.byType(HoldToReveal));
        Future<TestGesture> down(Offset o) async {
          final g = await tester.createGesture();
          await g.down(c + o, timeStamp: now);
          return g;
        }

        final a = await down(const Offset(-20, 0));
        final b = await down(const Offset(30, 0));
        await wait(firstLiftsAt);
        await a.up(timeStamp: now);
        await wait(600);
        said.add('second finger still down: card up ${up()}');
        await b.up(timeStamp: now);
        await wait(800);
        said.add('both off: up ${up()}, taps $taps');
        taps = 0;
        final t = await down(Offset.zero);
        await wait(60);
        await t.up(timeStamp: now);
        await wait(600);
        said.add('next tap heard: $taps, card up ${up()}');
        taps = 0;
        final h = await down(Offset.zero);
        await wait(600);
        said.add('next hold: card up ${up()}');
        await h.up(timeStamp: now);
        await wait(900);
        said.add('let go: up ${up()}');
        final t2 = await down(Offset.zero);
        await wait(60);
        await t2.up(timeStamp: now);
        await wait(600);
        said.add('tap after: $taps');
        // ignore: avoid_print
        print(
          'SAID inPlace $inPlace, first lifts $firstLiftsAt ms: ${said.join('; ')}',
        );
      });
    }
  }
}
