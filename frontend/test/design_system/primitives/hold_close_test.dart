import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';
import 'package:midnight_village/design_system/primitives/paper_flip.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/shell_setup.dart';

final _hold = find.byType(HoldToReveal);
final _face = find.byType(HeldFace);
final _flip = find.byType(PaperFlip);
final _sheet = find.descendant(
  of: _flip,
  matching: find.byWidgetPredicate(
    (w) => w is PaperCard && w.lift == PaperLift.heroSlab,
  ),
);

Future<void> _pump(
  WidgetTester tester,
  List<bool> changes, {
  Dress dress = Dress.paper,
}) => pumpSkinned(
  tester,
  DressScope(
    dress: dress,
    child: HoldToReveal(
      inPlace: true,
      reach: 42,
      target: 'Your card',
      face: FaceContent.roleText(RoleId.seer),
      onRevealChanged: changes.add,
      cover: const SizedBox(width: 280, height: 340),
    ),
  ),
);

// Check the first closed frame while the face side is still toward us.
// Waiting until the animation settles would miss the disclosure.
void _closed(WidgetTester tester, Rect previous) {
  expect(tester.widget<PaperFlip>(_flip).turned, isFalse);
  expect(find.byType(HeldFace, skipOffstage: false), findsNothing);
  expect(find.text('Seer', skipOffstage: false), findsNothing);
  expect(find.bySemanticsLabel(RegExp('Seer')), findsNothing);
  expect(tester.getRect(_sheet), previous);
  expect(
    find.descendant(of: _sheet, matching: find.byType(Text)),
    findsNothing,
  );
}

void main() {
  for (final dress in Dress.values) {
    testWidgets('04 $dress: let go, then hold again during the return', (
      tester,
    ) async {
      final changes = <bool>[];
      await _pump(tester, changes, dress: dress);
      final frame = tester.getRect(_hold);
      final finger = await holdDown(tester, _hold);
      final open = tester.getRect(_face);
      expect(open.bottom, frame.bottom + 42);
      expect(find.text('Seer'), findsWidgets);
      await finger.up();
      await tester.pump();
      _closed(tester, open);
      expect(changes, [true, false]);

      // A fresh touch is accepted before the reversing turn has landed.
      final again = await holdDown(tester, _hold);
      expect(tester.getRect(_face), open);
      expect(find.text('Seer'), findsWidgets);
      await again.up();
      await tester.pump();
      _closed(tester, open);
      await tester.pump(PaperFlip.turnBack);
      expect(_sheet, findsNothing);
      expect(tester.getRect(_hold), frame);
      expect(changes, [true, false, true, false]);
    });
  }

  testWidgets('a reader gets the secret only while the card is open, '
      'even on immediate reactivation', (tester) async {
    final changes = <bool>[];
    await _pump(tester, changes);
    Future<void> activate() async {
      tester.semantics.tap(find.semantics.byLabel(RegExp('^Your card')));
      await tester.pump();
    }

    for (var i = 0; i < 2; i++) {
      await activate();
      await tester.pump(HoldToReveal.flip);
      expect(find.bySemanticsLabel(RegExp('Seer')), findsWidgets);
      final open = tester.getRect(_face);
      await activate();
      _closed(tester, open);
    }
    expect(changes, [true, false, true, false]);
  });

  for (final slow in [false, true]) {
    testWidgets('04 ${slow ? "slow" : "short"} tap stays open for reading '
        'and the next tap covers at once', (tester) async {
      final shell = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      await shell.settle(tester);
      final center = tester.getCenter(find.byType(FaceDownCard));
      if (slow) {
        const start = Duration(seconds: 20);
        const held = Duration(milliseconds: 220);
        final finger = await tester.createGesture();
        await finger.down(center, timeStamp: start);
        await tester.pump(HoldToReveal.holdDelay);
        await tester.pump(held - HoldToReveal.holdDelay);
        await finger.up(timeStamp: start + held);
        await tester.pump();
      } else {
        await pressAtLikeAFinger(tester, center);
      }
      await shell.settle(tester);
      expect(find.text('Seer'), findsWidgets);
      final open = tester.getRect(_face);
      await pressAtLikeAFinger(tester, center);
      _closed(tester, open);
      expect(shell.posts('/ready/'), 0);
      await shell.close(tester);
    });
  }

  testWidgets('a hold processed at lift still gets its full late look, '
      'then the first closed frame has no role', (tester) async {
    final changes = <bool>[];
    await _pump(tester, changes);
    const start = Duration(seconds: 30);
    final finger = TestPointer(9);
    await tester.sendEventToBinding(
      finger.down(tester.getCenter(_hold), timeStamp: start),
    );
    await tester.pump();
    await tester.sendEventToBinding(
      finger.up(timeStamp: start + const Duration(milliseconds: 1600)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final open = tester.getRect(_face);
    expect(find.text('Seer'), findsWidgets);
    expect(changes, [true]);
    await tester.pump(HoldToReveal.flip * 2);
    _closed(tester, open);
    expect(changes, [true, false]);
  });
}
