import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/lost_fingers.dart';
import 'package:midnight_village/design_system/feel/upright.dart';
import 'package:midnight_village/design_system/feel/upright_sign.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';

const _upright = Size(360, 640);
const _sideways = Size(640, 280);

final _sign = find.byType(UprightSign);
final _line = find.text('${CommonCopy.upright}');

void _hold(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

Future<void> _turn(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  await tester.pump();
  await tester.pump();
}

double _turns(WidgetTester tester) => tester
    .widget<RotationTransition>(
      find.descendant(of: _sign, matching: find.byType(RotationTransition)),
    )
    .turns
    .value;

double _ink(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.descendant(of: _sign, matching: find.byType(FadeTransition)),
    )
    .opacity
    .value;

var _taps = 0;

Widget _app() => MaterialApp(
  theme: skinTheme(skinsUnderTest.values.first),
  builder: (context, child) => LostFingers(
    child: GroundScope(
      ground: GroundKind.night,
      child: Upright(child: child!),
    ),
  ),
  home: Scaffold(
    body: Builder(
      builder: (context) => ListView(
        children: [
          const TextField(),
          TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => const SizedBox(height: 200, child: Text('sheet')),
            ),
            child: const Text('open'),
          ),
          GestureDetector(
            onTap: () => _taps++,
            child: const SizedBox(height: 300, child: Text('tap')),
          ),
          const SizedBox(height: 900),
        ],
      ),
    ),
  ),
);

void main() {
  group('a phone is held sideways', () {
    for (final size in const [
      Size(640, 280),
      Size(750, 331),
      Size(568, 232),
      Size(932, 353),
    ]) {
      test('at $size', () => expect(heldSideways(size), isTrue));
    }
    for (final (size, what) in const [
      (Size(360, 560), 'a small phone upright'),
      (Size(320, 250), 'a small phone, its keyboard open'),
      (Size(430, 300), 'a large phone, its keyboard open'),
      (Size(768, 954), 'a tablet'),
      (Size(1024, 690), 'a tablet on its side'),
      (Size(1280, 800), 'a desktop window'),
    ]) {
      test('not at $size: $what', () => expect(heldSideways(size), isFalse));
    }
  });

  testWidgets('the app itself is covered, and only while sideways', (
    tester,
  ) async {
    _hold(tester, _upright);
    await tester.pumpWidget(const ProviderScope(child: App()));
    await tester.pump();
    expect(_sign, findsNothing);
    await _turn(tester, _sideways);
    expect(_sign, findsOneWidget);
    await _turn(tester, _upright);
    expect(_sign, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('typed text, the cursor and the scroll are where they were', (
    tester,
  ) async {
    _hold(tester, _upright);
    await tester.pumpWidget(_app());
    await tester.enterText(find.byType(TextField), 'Wilhelmina');
    final list = tester.state<ScrollableState>(
      find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    );
    list.position.jumpTo(30);
    await tester.pump();
    final field = tester.state(find.byType(EditableText));
    await _turn(tester, _sideways);
    expect(tester.testTextInput.isVisible, isFalse, reason: 'no keyboard');
    await _turn(tester, _upright);
    expect(tester.state(find.byType(EditableText)), same(field));
    expect(find.text('Wilhelmina'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    expect(list.position.pixels, 30);
  });

  testWidgets('an open sheet is covered, and still open after', (tester) async {
    _hold(tester, _upright);
    await tester.pumpWidget(_app());
    await pressLikeAFinger(tester, find.text('open'));
    await tester.pumpAndSettle();
    await _turn(tester, _sideways);
    expect(find.text('sheet'), findsNothing);
    expect(find.text('sheet', skipOffstage: false), findsOneWidget);
    await _turn(tester, _upright);
    expect(find.text('sheet').hitTestable(), findsOneWidget);
  });

  testWidgets('under the cover nothing is touched or read out, and the cover '
      'says its line and has no control', (tester) async {
    final semantics = tester.ensureSemantics();
    _hold(tester, _upright);
    await tester.pumpWidget(_app());
    _taps = 0;
    await _turn(tester, _sideways);
    for (var x = 20.0; x < _sideways.width; x += 60) {
      for (var y = 20.0; y < _sideways.height; y += 60) {
        await tester.tapAt(Offset(x, y));
      }
    }
    await tester.pump();
    expect(_taps, 0);
    expect(_sign, findsOneWidget, reason: 'no tap sends it away');
    expect(find.semantics.byLabel('tap'), findsNothing);
    expect(find.semantics.byLabel('${CommonCopy.upright}'), findsOne);
    expect(find.semantics.byAction(SemanticsAction.tap), findsNothing);
    await _turn(tester, _upright);
    await pressLikeAFinger(tester, find.text('tap'));
    expect(_taps, 1);
    semantics.dispose();
  });

  testWidgets('the line is whole and readable on the lowest phone', (
    tester,
  ) async {
    _hold(tester, const Size(568, 232));
    await tester.pumpWidget(_app());
    final text = tester.renderObject<RenderParagraph>(
      find.descendant(of: _line, matching: find.byType(RichText)),
    );
    expect(text.didExceedMaxLines, isFalse);
    expect(
      text.textScaler.scale(text.text.style!.fontSize!),
      greaterThanOrEqualTo(ReadingFloor.act),
    );
    final box = tester.getRect(_line);
    expect(
      (Offset.zero & const Size(568, 232)).expandToInclude(box).size,
      (const Size(568, 232)),
    );
  });

  for (final size in const [Size(568, 232), Size(640, 280), Size(932, 353)]) {
    testWidgets('all the way round at $size the sheet is tall, whole on the '
        'screen and clear of the words', (tester) async {
      _hold(tester, size);
      await tester.pumpWidget(_app());
      final sheet = tester.getRect(
        find.descendant(of: _sign, matching: find.byType(RotationTransition)),
      );
      expect(sheet.height, greaterThan(sheet.width));
      final reach = sheet.size.bottomRight(Offset.zero).distance / 2;
      final round = Rect.fromCircle(center: sheet.center, radius: reach);
      expect(round.top, greaterThanOrEqualTo(0));
      expect(round.bottom, lessThanOrEqualTo(size.height));
      expect(round.left, greaterThanOrEqualTo(0));
      expect(round.right, lessThanOrEqualTo(tester.getRect(_line).left));
    });
  }

  testWidgets('the village lies, turns up once and rests upright far longer '
      'than the turn; then it lies and turns again, never the wrong way', (
    tester,
  ) async {
    _hold(tester, _sideways);
    await tester.pumpWidget(_app());
    const step = Duration(milliseconds: 50);
    final seen = <({double turn, double ink})>[];
    for (var i = 0; i < 600; i++) {
      seen.add((turn: _turns(tester), ink: _ink(tester)));
      await tester.pump(step);
    }
    expect(seen.first, (turn: -0.25, ink: 1.0));
    final stands = seen.indexWhere((s) => s.turn == 0);
    final starts = seen.lastIndexWhere((s) => s.turn == -0.25, stands);
    final turning = step * (stands - starts);
    final again = seen.indexWhere((s) => s.turn == -0.25, stands);
    final standing = step * (again - stands);
    expect(standing, greaterThan(turning * 5));
    expect(standing, greaterThan(const Duration(seconds: 7)));
    for (var i = 1; i < seen.length; i++) {
      if (seen[i].turn < seen[i - 1].turn) {
        expect(seen[i - 1].ink, lessThan(0.3), reason: 'out of sight, at $i');
      }
    }
    expect(seen.skip(again).any((s) => s.turn == 0), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with reduced motion the village lies still on its side', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    _hold(tester, _sideways);
    await tester.pumpWidget(_app());
    expect(_turns(tester), -0.25);
    await tester.pump(Motion.ambient * 0.6);
    expect(_turns(tester), -0.25);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
