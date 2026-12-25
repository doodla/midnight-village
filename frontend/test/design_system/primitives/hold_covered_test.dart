import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/face_up.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/pump_skinned.dart';

// A page that is no route (`PageOver`) over a card held to be seen: what a
// route over it does, it does too.

final _face = find.byType(HeldFace);

/// What the screen under the page was told: face up, face hidden.
class _Told {
  final changes = <bool>[];
  var revealed = 0;

  Widget build({required bool over, required bool open}) => MaterialApp(
    theme: skinTheme(skinsUnderTest.values.first),
    builder: (context, child) => PageOver(
      over: over,
      child: GroundScope(ground: GroundKind.night, child: child!),
    ),
    home: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: HoldToReveal(
          target: 'You',
          face: FaceContent.roleText(RoleId.seer),
          open: open,
          onRevealChanged: changes.add,
          onRevealed: () => revealed++,
          cover: const SizedBox.square(dimension: 200),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a face that would open by itself under a page does not: the '
      'screen is told it is hidden, nothing counts, and it does not come up '
      'when the page goes; a hold shows it', (tester) async {
    final told = _Told();
    await tester.pumpWidget(told.build(over: true, open: false));
    await tester.pumpWidget(told.build(over: true, open: true));
    await tester.pump();
    expect(_face, findsNothing);
    expect(told.changes, [false]);

    await tester.pumpWidget(told.build(over: true, open: false));
    await tester.pumpWidget(told.build(over: false, open: false));
    await tester.pump();
    expect(_face, findsNothing);
    expect(told.revealed, 0);

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(HoldToReveal)),
    );
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump();
    expect(_face, findsOneWidget);
    expect(told.revealed, 1);
    await finger.up();
    await tester.pump();
    expect(told.changes, [false, true, false]);
  });

  testWidgets('a face already up goes as the page comes, and cannot be shown '
      'under it', (tester) async {
    final told = _Told();
    await tester.pumpWidget(told.build(over: false, open: false));
    await tester.pumpWidget(told.build(over: false, open: true));
    await tester.pump();
    expect(_face, findsOneWidget);
    await tester.pumpWidget(told.build(over: true, open: true));
    await tester.pump();
    expect(_face, findsNothing);
    expect(told.changes, [true, false]);

    tester.semantics.tap(find.semantics.byLabel(RegExp('^You')));
    await tester.pump();
    expect(_face, findsNothing);
    expect(told.revealed, 0);
  });
}
