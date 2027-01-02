// A press whose finger is still down as its screen goes does nothing on its
// lift (`FootGuard.gone`); a hold keeps its finger, and so does what lies over
// both screens (a sheet, its slider).

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';

class _Part extends StatelessWidget {
  const _Part(this.name, this.heard, {this.holds = false});

  final String name;
  final List<String> heard;
  final bool holds;

  @override
  Widget build(BuildContext context) => Pressable(
    holds: holds,
    builder: (context, press, child) => child!,
    child: Listener(
      onPointerCancel: (_) => heard.add('$name let go'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => heard.add(name),
        child: SizedBox.square(dimension: 100, child: Text(name)),
      ),
    ),
  );
}

void main() {
  for (final still in [false, true]) {
    final how = still ? ', reduce motion' : '';
    final heard = <String>[];
    setUp(heard.clear);

    Future<void> show(WidgetTester tester, int stage) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: Stack(
            children: [
              SceneSwitcher<int>(
                stage: stage,
                changeBetween: (_, _) => PhaseChange.crossfade,
                child: stage == 0
                    ? Row(
                        children: [
                          _Part('button', heard),
                          _Part('hold', heard, holds: true),
                        ],
                      )
                    : const SizedBox.expand(),
              ),
              Positioned(top: 200, child: _Part('sheet', heard)),
            ],
          ),
        ),
      ),
    );

    for (final (part, after) in [
      ('button', ['button let go']),
      ('hold', <String>[]),
      ('sheet', ['sheet']),
    ]) {
      testWidgets('a finger down on a $part as the screen changes$how', (
        tester,
      ) async {
        await show(tester, 0);
        final finger = await tester.startGesture(
          tester.getCenter(find.text(part)),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump(const Duration(milliseconds: 50));
        await show(tester, 1);
        await tester.pump(const Duration(milliseconds: 50));
        expect(heard, [if (part == 'button') 'button let go']);
        await finger.up();
        await tester.pumpAndSettle();
        // A hold's own lift is the hold's to read.
        if (part != 'hold') expect(heard, after);
      });
    }

    testWidgets('no change: the lift is the tap$how', (tester) async {
      await show(tester, 0);
      final finger = await tester.startGesture(
        tester.getCenter(find.text('button')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await show(tester, 0);
      await finger.up();
      await tester.pump();
      expect(heard, ['button']);
    });
  }
}
