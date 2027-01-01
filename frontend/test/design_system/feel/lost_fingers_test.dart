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
var _tapped = 0;

Widget _app({required bool inPlace, VoidCallback? onRevealed}) => MaterialApp(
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
            onTap: () => _tapped++,
            onLongPress: () => _held.add(RoleId.seer),
          ),
        ),
        HoldToReveal(
          target: 'Your card',
          face: FaceContent.roleText(RoleId.seer),
          onRevealed: onRevealed,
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

/// The page away and in front again, no pointer event on the way: put to the
/// back, or only out of focus.
const _ways = {
  'to the back': [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ],
  'out of focus': [AppLifecycleState.inactive, AppLifecycleState.resumed],
};

Future<void> _awayAndBack(WidgetTester tester, String way) async {
  for (final state in _ways[way]!) {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

bool _shown(WidgetTester tester) =>
    tester.widgetList(find.byType(HeldFace)).isNotEmpty;

void main() {
  for (final inPlace in [true, false]) {
    testWidgets('losing focus before the hold deadline keeps the secret '
        'hidden while inactive (in place: $inPlace)', (tester) async {
      var reveals = 0;
      await tester.pumpWidget(
        _app(inPlace: inPlace, onRevealed: () => reveals++),
      );
      final card = find.byType(HoldToReveal);
      final lost = await tester.startGesture(tester.getCenter(card));
      await tester.pump(const Duration(milliseconds: 40));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      await tester.pump(HoldToReveal.holdDelay);
      await tester.pump(_long);
      expect(reveals, 0, reason: 'a lost finger cannot unlock Ready');
      expect(_shown(tester), isFalse);
      expect(tester.getSemantics(card).label, startsWith('Your card, hidden'));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(_shown(tester), isFalse);
      tester.semantics.tap(find.semantics.byLabel(RegExp('^Your card')));
      await tester.pumpAndSettle();
      await lost.up();
      await tester.pump();
      expect(reveals, 1, reason: 'the screen reader can still reveal it');
      expect(_shown(tester), isTrue);
    });
  }

  for (final way in _ways.keys) {
    for (final inPlace in [true, false]) {
      testWidgets('a card held as the page went $way opens to the next '
          'fingers (${inPlace ? 'in place' : 'over it'})', (tester) async {
        await tester.pumpWidget(_app(inPlace: inPlace));
        final card = find.byType(HoldToReveal);
        await _hold(tester, card);
        expect(_shown(tester), isTrue);
        await _awayAndBack(tester, way);
        expect(_shown(tester), isFalse);
        for (var i = 1; i <= 3; i++) {
          final finger = await _hold(tester, card);
          expect(_shown(tester), isTrue, reason: 'hold $i after it');
          await finger.up();
          await tester.pumpAndSettle();
          expect(_shown(tester), isFalse);
        }
      });
    }

    testWidgets('a finger lost $way before it was a hold opens nothing by '
        'itself, and the next hold does', (tester) async {
      await tester.pumpWidget(_app(inPlace: true));
      final card = find.byType(HoldToReveal);
      await tester.startGesture(tester.getCenter(card));
      await _awayAndBack(tester, way);
      await tester.pump(_long);
      await tester.pump(_long);
      expect(_shown(tester), isFalse);
      final next = await _hold(tester, card);
      expect(_shown(tester), isTrue);
      await next.up();
      await tester.pumpAndSettle();
      expect(_shown(tester), isFalse);
    });

    testWidgets('a role card held as the page went $way takes the next hold', (
      tester,
    ) async {
      _held.clear();
      await tester.pumpWidget(_app(inPlace: true));
      final card = find.byType(RoleCard);
      await _hold(tester, card);
      await _awayAndBack(tester, way);
      await _hold(tester, card);
      expect(_held, hasLength(2));
    });

    testWidgets('$way: a lift that comes after all finds nothing', (
      tester,
    ) async {
      await tester.pumpWidget(_app(inPlace: true));
      final card = find.byType(HoldToReveal);
      final late = await _hold(tester, card);
      await _awayAndBack(tester, way);
      final next = await _hold(tester, card);
      await late.up();
      await tester.pumpAndSettle();
      expect(_shown(tester), isTrue, reason: 'the finger on it still holds');
      await next.up();
      await tester.pumpAndSettle();
      expect(_shown(tester), isFalse);
    });
  }

  testWidgets('a finger that lands out of focus, lost as the page then goes '
      'to the back', (tester) async {
    await tester.pumpWidget(_app(inPlace: true));
    final card = find.byType(HoldToReveal);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    await _hold(tester, card);
    for (final state in _ways['to the back']!.skip(1)) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(_shown(tester), isFalse);
    final next = await _hold(tester, card);
    expect(_shown(tester), isTrue);
    await next.up();
    await tester.pumpAndSettle();
    expect(_shown(tester), isFalse);
  });

  testWidgets('a finger just landed as the page goes to the back never '
      'becomes a hold there', (tester) async {
    _held.clear();
    await tester.pumpWidget(_app(inPlace: true));
    await tester.startGesture(tester.getCenter(find.byType(RoleCard)));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump(_long);
    await tester.pump();
    await tester.pump(_long);
    expect(_held, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(_long);
    await tester.pump();
    expect(_held, isEmpty);
  });

  testWidgets('the tap that brings the focus back is a tap', (tester) async {
    _tapped = 0;
    await tester.pumpWidget(_app(inPlace: true));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(RoleCard)),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    expect(_tapped, 1);
  });
}
