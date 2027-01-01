import 'package:flutter/foundation.dart';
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

Widget _app({Widget? home}) => MaterialApp(
  theme: skinTheme(skinsUnderTest.values.first),
  builder: (context, child) => LostFingers(
    child: GroundScope(
      ground: GroundKind.night,
      child: Upright(child: child!),
    ),
  ),
  home:
      home ??
      Scaffold(
        body: Builder(
          builder: (context) => ListView(
            children: [
              const TextField(),
              TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) =>
                      const SizedBox(height: 200, child: Text('sheet')),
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
      Size(932, 430),
      Size(956, 440),
      Size(998, 448),
    ]) {
      test('at $size', () => expect(heldSideways(size), isTrue));
    }
    for (final (size, what) in const [
      (Size(360, 560), 'a small phone upright'),
      (Size(320, 250), 'a small phone, its keyboard open'),
      (Size(430, 300), 'a large phone, its keyboard open'),
      (Size(768, 954), 'a tablet'),
      (Size(1024, 690), 'a tablet on its side'),
      (Size(960, 600), 'a small tablet on its side'),
      (Size(960, 496), 'a small tablet on its side, under browser bars'),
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

  testWidgets(
    'a low window of a computer is never covered; a phone of that size is',
    (tester) async {
      for (final size in const [Size(910, 422), Size(853, 400)]) {
        _hold(tester, size);
        await tester.pumpWidget(const ProviderScope(child: App()));
        await tester.pump();
        expect(_sign, switch (defaultTargetPlatform) {
          TargetPlatform.android || TargetPlatform.iOS => findsOneWidget,
          _ => findsNothing,
        }, reason: '$size');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      }
    },
    variant: TargetPlatformVariant.all(),
  );

  group('a keyboard sliding away is not a turn', () {
    // What the view reports, in order: size and the keyboard's height.
    Future<void> report(WidgetTester tester, (Size, double) seen) async {
      tester.view.viewInsets = FakeViewPadding(bottom: seen.$2);
      await _turn(tester, seen.$1);
    }

    for (final (open, low) in const [
      (Size(840, 700), [388.0, 440.0, 620.0]),
      (Size(673, 841), [438.0, 449.0, 635.0]),
    ]) {
      testWidgets('at $open: no longer reported, then gone in steps', (
        tester,
      ) async {
        _hold(tester, open);
        await tester.pumpWidget(_app());
        for (var time = 0; time < 2; time++) {
          await report(tester, (open, open.height - low.first));
          for (final height in low) {
            await report(tester, (Size(open.width, height), 0));
            expect(_sign, findsNothing, reason: '$height high');
            await tester.pump(const Duration(milliseconds: 100));
          }
          await report(tester, (open, 0));
          await tester.pump(const Duration(seconds: 2));
          expect(_sign, findsNothing);
        }
      });
    }

    const phone = Size(412, 780);
    for (final (what, reports) in const [
      ('its keyboard open', [(phone, 300.0), (Size(780, 332), 0.0)]),
      (
        'the keyboard still reported',
        [(phone, 300.0), (Size(892, 412), 300.0), (Size(892, 412), 0.0)],
      ),
      (
        'its old height reported first, while typing',
        [
          (phone, 300.0),
          (Size(915, 480), 0.0),
          (Size(915, 480), 360.0),
          (Size(915, 350), 0.0),
        ],
      ),
      (
        'its old height reported first, the cursor in a field',
        [
          (phone, 300.0),
          (phone, 0.0),
          (Size(915, 724), 0.0),
          (Size(915, 724), 374.0),
          (Size(915, 350), 0.0),
        ],
      ),
      (
        'folded while typing',
        [
          (Size(673, 841), 400.0),
          (Size(360, 700), 400.0),
          (Size(360, 700), 0.0),
          (Size(700, 300), 0.0),
        ],
      ),
    ]) {
      testWidgets('a phone turned, $what, is covered within a second, every '
          'time, and stays so', (tester) async {
        _hold(tester, reports.first.$1);
        await tester.pumpWidget(_app());
        await tester.showKeyboard(find.byType(TextField));
        for (var time = 0; time < 2; time++) {
          for (final seen in reports) {
            await report(tester, seen);
          }
          await tester.pump(const Duration(seconds: 1));
          await tester.pump();
          expect(_sign, findsOneWidget, reason: 'turn $time');
          await report(tester, (reports.last.$1, 200));
          await report(tester, (reports.last.$1, 0));
          expect(_sign, findsOneWidget, reason: 'a keyboard under the cover');
        }
        await report(tester, (phone, 0));
        expect(_sign, findsNothing);
      });
    }

    testWidgets('under a late cover the app is laid out as when upright', (
      tester,
    ) async {
      const tall = Size(915, 724);
      late Size size;
      _hold(tester, tall);
      await tester.pumpWidget(
        _app(
          home: Builder(
            builder: (context) {
              size = MediaQuery.sizeOf(context);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      await report(tester, (tall, 374));
      await report(tester, (const Size(915, 350), 0));
      expect(_sign, findsNothing);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(_sign, findsOneWidget);
      expect(size, tall);
    });

    testWidgets('a small tablet turned while typing: a changed width is a '
        'turn, covered at once', (tester) async {
      _hold(tester, const Size(700, 840));
      await tester.pumpWidget(_app());
      await report(tester, (const Size(700, 840), 400));
      await report(tester, (const Size(840, 300), 0));
      expect(_sign, findsOneWidget);
      await report(tester, (const Size(840, 700), 0));
      expect(_sign, findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(_sign, findsNothing);
    });

    testWidgets('an app opened sideways is covered, and again on a reload', (
      tester,
    ) async {
      _hold(tester, _sideways);
      for (var open = 0; open < 2; open++) {
        await tester.pumpWidget(_app());
        expect(_sign, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('typed text and the scroll are where they were; the keyboard '
      'stays away until the field is tapped', (tester) async {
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
    final focus = tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode;
    await _turn(tester, _sideways);
    expect(tester.testTextInput.isVisible, isFalse, reason: 'no keyboard');
    for (final size in const [Size(360, 280), _upright]) {
      await _turn(tester, size);
      expect(focus.hasFocus, isFalse, reason: '$size');
      expect(tester.testTextInput.isVisible, isFalse, reason: '$size');
    }
    expect(tester.state(find.byType(EditableText)), same(field));
    expect(find.text('Wilhelmina'), findsOneWidget);
    expect(list.position.pixels, 30);
    list.position.jumpTo(0);
    await tester.pump();
    await pressLikeAFinger(tester, find.byType(TextField));
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  group('under the cover the app is laid out as when last upright', () {
    late BoxConstraints room;
    late MediaQueryData media;
    Future<void> covered(WidgetTester tester) async {
      _hold(tester, _upright);
      tester.view.padding = const FakeViewPadding(top: 40);
      tester.view.viewPadding = const FakeViewPadding(top: 40, bottom: 20);
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpWidget(
        _app(
          home: LayoutBuilder(
            builder: (context, constraints) {
              room = constraints;
              media = MediaQuery.of(context);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      tester.view.padding = const FakeViewPadding(left: 50);
      tester.view.viewPadding = const FakeViewPadding(left: 50);
      tester.view.viewInsets = FakeViewPadding.zero;
      await _turn(tester, _sideways);
      expect(_sign, findsOneWidget);
    }

    testWidgets('its room', (tester) async {
      await covered(tester);
      expect(room.biggest, _upright);
    });
    testWidgets('the size it reads', (tester) async {
      await covered(tester);
      expect(media.size, _upright);
    });
    testWidgets('the keyboard it reads', (tester) async {
      await covered(tester);
      expect(media.viewInsets, const EdgeInsets.only(bottom: 250));
    });
    testWidgets('the notch it reads', (tester) async {
      await covered(tester);
      expect(media.padding, const EdgeInsets.only(top: 40));
      expect(media.viewPadding, const EdgeInsets.only(top: 40, bottom: 20));
    });
    testWidgets('and by the phone as it is, once upright again', (
      tester,
    ) async {
      await covered(tester);
      tester.view.padding = FakeViewPadding.zero;
      await _turn(tester, const Size(360, 700));
      expect(room.biggest, const Size(360, 700));
      expect(media.size, const Size(360, 700));
      expect(media.viewInsets, EdgeInsets.zero);
    });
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

  for (final size in const [Size(568, 232), Size(640, 280), Size(998, 448)]) {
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
