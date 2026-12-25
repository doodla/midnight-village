import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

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
