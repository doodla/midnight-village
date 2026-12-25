import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/foot_row.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/waiting_tags.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

/// 04: a tap opens the card as on the night board and My night, for its
/// reading time or until the next tap. One gesture, everywhere.

Finder get _face => find.byType(HeldFace);
Finder get _button => find.byType(PrimaryButton).last;
Words _says(WidgetTester tester) => tester.widget<PrimaryButton>(_button).label;

Future<void> _turn(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(HoldToReveal.flip);
  }
}

Future<(ShellSetup, Offset)> _opened(WidgetTester tester) async {
  final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
  await s.settle(tester);
  expect(_says(tester), CardCopy.readyLocked);
  final card = tester.getCenter(find.byType(FaceDownCard));
  await pressAtLikeAFinger(tester, card);
  await _turn(tester);
  expect(_face, findsOneWidget);
  return (s, card);
}

Future<void> _covered(WidgetTester tester, ShellSetup s) async {
  await _turn(tester);
  expect(_face, findsNothing);
  expect(_says(tester), CardCopy.ready, reason: 'they have seen it');
  expect(s.posts('/ready/'), 0);
  await s.close(tester);
}

void main() {
  testWidgets('a tap opens the card; it covers by itself', (tester) async {
    final (s, _) = await _opened(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(_face, findsOneWidget);
    await tester.pump(const Duration(seconds: 14));
    await _covered(tester, s);
  });

  testWidgets('the next tap on it covers it', (tester) async {
    final (s, card) = await _opened(tester);
    await pressAtLikeAFinger(tester, card);
    await _covered(tester, s);
  });

  testWidgets('a tap where Ready was covers it, and is not Ready', (
    tester,
  ) async {
    final (s, _) = await _opened(tester);
    await pressAtLikeAFinger(tester, tester.getCenter(_button));
    await _covered(tester, s);
  });

  // Nothing in the foot answers the tap that puts the card down: not what
  // stands there, nor what is between or beside it.
  for (final (where, spot) in <(String, Offset Function(WidgetTester))>[
    ('on a name', (t) => t.getCenter(find.byType(NameTag).first)),
    (
      'between the names and Ready',
      (t) => Offset(
        t.getCenter(_button).dx,
        (t.getRect(find.byType(WaitingTags)).bottom + t.getRect(_button).top) /
            2,
      ),
    ),
    (
      'where the cog was',
      (t) => Offset(FootRow.edge + 20, t.getCenter(_button).dy),
    ),
    (
      'in the corner at the right',
      (t) => Offset(
        t.getRect(find.byType(WaitingTags)).right - 20,
        t.getCenter(_button).dy,
      ),
    ),
    (
      'under Ready',
      (t) => t.getRect(_button).bottomCenter + const Offset(0, 6),
    ),
  ]) {
    testWidgets('a tap $where covers it, and presses nothing', (tester) async {
      final (s, _) = await _opened(tester);
      await pressAtLikeAFinger(tester, spot(tester));
      await _covered(tester, s);
    });
  }

  testWidgets('a screen reader still presses Ready with the card open', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final (s, _) = await _opened(tester);
    s.answerPost('/ready/', 'game/ready_look');
    final ready = tester.getSemantics(_button);
    ready.owner!.performAction(ready.id, SemanticsAction.tap);
    await tester.pump();
    expect(s.posts('/ready/'), 1);
    semantics.dispose();
    await s.close(tester);
  });

  testWidgets('a hold on the open card keeps it past its reading time, and '
      'covers it on release', (tester) async {
    final (s, card) = await _opened(tester);
    final finger = await tester.startGesture(card);
    await tester.pump(const Duration(seconds: 16));
    await _turn(tester);
    expect(_face, findsOneWidget);
    await finger.up();
    await _covered(tester, s);
  });

  for (final onReady in [true, false]) {
    testWidgets('a tap just as it covered itself is nobody\'s, where '
        '${onReady ? 'Ready is' : 'the card lies'}', (tester) async {
      final (s, card) = await _opened(tester);
      for (var i = 0; i < 200 && _face.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(_face, findsNothing);
      await pressAtLikeAFinger(
        tester,
        onReady ? tester.getCenter(_button) : card,
      );
      await _covered(tester, s);
    });
  }

  testWidgets('a moment later Ready is Ready', (tester) async {
    final (s, _) = await _opened(tester);
    s.answerPost('/ready/', 'game/ready_look');
    await tester.pump(const Duration(seconds: 16));
    await _turn(tester);
    await tester.pump(lateTouch);
    await pressLikeAFinger(tester, _button);
    await tester.pump();
    expect(s.posts('/ready/'), 1);
    await s.close(tester);
  });
}
