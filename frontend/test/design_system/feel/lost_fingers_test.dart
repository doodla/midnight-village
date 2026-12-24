import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/lost_fingers.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/pump_skinned.dart';

// A page put away under a finger may never get the lift. What the finger was
// on must take the next one: the card held for its secret, turned in place or
// shown over it, and a role card held for its rules. The harness never sends
// the lost finger's lift (`TestGesture` simply left).

final _held = <RoleId>[];

Widget _app({required bool inPlace}) => MaterialApp(
  theme: skinTheme(skinsUnderTest.values.first),
  builder: (context, child) => LostFingers(
    child: GroundScope(ground: GroundKind.night, child: child!),
  ),
  home: Scaffold(
    body: Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SizedBox(
          width: 90,
          child: RoleCard(
            role: RoleId.seer,
            size: RoleCardSize.small,
            onTap: () {},
            onLongPress: () => _held.add(RoleId.seer),
          ),
        ),
        HoldToReveal(
          target: 'Your card',
          face: FaceContent.roleText(RoleId.seer),
          inPlace: inPlace,
          cover: const SizedBox.square(dimension: 200),
        ),
        const SizedBox(height: 40),
      ],
    ),
  ),
);

/// Long enough for every hold in the kit.
const _long = Duration(milliseconds: 700);

Future<TestGesture> _hold(WidgetTester tester, Finder on) async {
  final finger = await tester.startGesture(tester.getCenter(on));
  await tester.pump(_long);
  await tester.pump();
  await tester.pump(_long);
  return finger;
}

/// The page to the back and to the front again, no pointer event on the way.
Future<void> _awayAndBack(WidgetTester tester) async {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

bool _shown(WidgetTester tester) =>
    tester.widgetList(find.byType(HeldFace)).isNotEmpty;

void main() {
  for (final inPlace in [true, false]) {
    testWidgets('a card held as the page went away opens to the next finger '
        '(${inPlace ? 'in place' : 'over it'})', (tester) async {
      await tester.pumpWidget(_app(inPlace: inPlace));
      final card = find.byType(HoldToReveal);
      await _hold(tester, card);
      expect(_shown(tester), isTrue);
      await _awayAndBack(tester);
      expect(_shown(tester), isFalse);
      for (var i = 0; i < 2; i++) {
        final finger = await _hold(tester, card);
        expect(_shown(tester), isTrue, reason: 'hold ${i + 1} after it');
        await finger.up();
        await tester.pumpAndSettle();
        expect(_shown(tester), isFalse);
      }
    });
  }

  testWidgets('a finger lost before it was a hold does not count either', (
    tester,
  ) async {
    await tester.pumpWidget(_app(inPlace: true));
    final card = find.byType(HoldToReveal);
    await tester.startGesture(tester.getCenter(card));
    await _awayAndBack(tester);
    expect(_shown(tester), isFalse);
    await _hold(tester, card);
    expect(_shown(tester), isTrue);
  });

  testWidgets('a role card held as the page went away takes the next hold', (
    tester,
  ) async {
    _held.clear();
    await tester.pumpWidget(_app(inPlace: true));
    final card = find.byType(RoleCard);
    await _hold(tester, card);
    await _awayAndBack(tester);
    await _hold(tester, card);
    expect(_held, hasLength(2));
  });

  testWidgets('a lift that comes after all finds nothing, and a page only '
      'out of focus keeps its finger', (tester) async {
    await tester.pumpWidget(_app(inPlace: true));
    final card = find.byType(HoldToReveal);
    final late = await _hold(tester, card);
    await _awayAndBack(tester);
    await late.up();
    expect(tester.takeException(), isNull);

    // A notification over the page: the same finger still lifts by itself.
    final finger = await tester.startGesture(tester.getCenter(card));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(_long);
    await tester.pump();
    await tester.pump(_long);
    expect(_shown(tester), isTrue);
    await finger.up();
    await tester.pumpAndSettle();
    expect(_shown(tester), isFalse);
  });
}
