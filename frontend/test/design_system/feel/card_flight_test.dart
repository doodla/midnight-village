import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/card_flight.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/paper_flip.dart';

import '../../helpers/finger.dart' show fingerFrame;

/// A card flies only from the screen shown just before the one it lands on:
/// with a screen between them (05 between 04 and the board), it is simply
/// in its place. The take-off stays in the tree throughout, as a leaving
/// screen does in the shell's switcher.
Widget _app(ValueNotifier<int> stage, {Matrix4? drawn}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(400, 800)),
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (_) => ValueListenableBuilder(
            valueListenable: stage,
            builder: (_, at, _) => _Stages(stage: at, drawn: drawn),
          ),
        ),
      ],
    ),
  ),
);

class _Stages extends StatelessWidget {
  const _Stages({required this.stage, this.drawn});

  final int stage;

  /// How the take-off picture is drawn over its place (a turn, a scale).
  final Matrix4? drawn;

  /// Into the landing screen the card is carried; every other change is a
  /// crossfade.
  static PhaseChange _between(int from, int to) => to == 2
      ? const PhaseChange(
          'carry',
          beats: [Beat.carry(length: Motion.carry)],
          carries: [Carry(CardFlightTag.own, CardFlightTag.own)],
        )
      : PhaseChange.crossfade;

  @override
  Widget build(BuildContext context) => CardFlight<int>(
    stage: stage,
    changeBetween: _between,
    child: Stack(
      children: [
        Positioned(
          left: 10,
          top: 10,
          width: 300,
          height: 400,
          child: CardFlightFrom(
            tag: CardFlightTag.own,
            child: Transform(
              alignment: Alignment.center,
              transform: drawn ?? Matrix4.identity(),
              child: const CardFlightPicture(child: SizedBox.expand()),
            ),
          ),
        ),
        if (stage == 2)
          Positioned(
            left: 20,
            top: 600,
            width: 90,
            height: 120,
            child: CardFlightTo(
              tag: CardFlightTag.own,
              flying: (_) => const SizedBox.expand(),
              child: const CardFlightPicture(child: SizedBox.expand()),
            ),
          ),
      ],
    ),
  );
}

Finder get _flying => find.byKey(CardFlight.flyingKey);

Future<ValueNotifier<int>> _pump(WidgetTester tester, {Matrix4? drawn}) async {
  final stage = ValueNotifier(0);
  addTearDown(stage.dispose);
  await tester.pumpWidget(_app(stage, drawn: drawn));
  return stage;
}

/// Where `drawnRect` is declared, as `file:line`.
String get _drawnRect {
  const file = 'lib/design_system/feel/card_flight_boxes.dart';
  final lines = File(file).readAsLinesSync();
  final at = lines.indexWhere((l) => l.contains('Rect get drawnRect'));
  return 'frontend/$file:${at + 1}';
}

/// The flying picture keeps its own shape: drawn at its laid-out width and
/// height scaled alike.
void _cardShaped(WidgetTester tester, String when) {
  final rect = tester.getRect(_flying);
  final own = tester.getSize(_flying);
  final height = rect.width * own.height / own.width;
  expect(
    (rect.height - height).abs(),
    lessThan(0.5),
    reason:
        '$_drawnRect: $when the flying card is drawn ${rect.size}, not the '
        'shape of its picture $own: it is squashed. Fix: _PictureBox.drawnRect '
        'gives a flight\'s ends the picture\'s own shape, centred where it is '
        'drawn, scaled by the larger of drawn to laid-out width and height.',
  );
}

/// Every [_steps] of the paper's turn, from face down to face up.
const _steps = 12;

void main() {
  testWidgets('straight from the take-off screen: it flies', (tester) async {
    final stage = await _pump(tester);
    stage.value = 2;
    await tester.pump();
    expect(_flying, findsOneWidget);
    expect(tester.getRect(_flying), const Rect.fromLTWH(10, 10, 300, 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(_flying, findsNothing);
  });

  testWidgets('with a screen between them: no flight', (tester) async {
    final stage = await _pump(tester);
    stage.value = 1;
    await tester.pump();
    stage.value = 2;
    await tester.pump();
    expect(_flying, findsNothing);
  });

  final turns = {
    for (var step = 0; step <= _steps; step++)
      'turned ${step * 180 ~/ _steps} degrees': Matrix4.identity()
        ..setEntry(3, 2, PaperFlip.perspective)
        ..rotateY(step / _steps * math.pi),
    'scaled to ${1 - PaperFlip.dip}': Matrix4.diagonal3Values(
      1 - PaperFlip.dip,
      1 - PaperFlip.dip,
      1,
    ),
  };
  for (final MapEntry(key: how, value: drawn) in turns.entries) {
    testWidgets('taking off $how: the card keeps its shape in every frame', (
      tester,
    ) async {
      final stage = await _pump(tester, drawn: drawn);
      stage.value = 2;
      await tester.pump();
      var elapsed = Duration.zero;
      while (_flying.evaluate().isNotEmpty) {
        _cardShaped(tester, 'taking off $how, at ${elapsed.inMilliseconds} ms');
        await tester.pump(fingerFrame);
        elapsed += fingerFrame;
      }
      expect(elapsed, greaterThan(Duration.zero), reason: 'it flew');
    });
  }

  testWidgets('a uniform scale is kept: it takes off as large as it is drawn', (
    tester,
  ) async {
    const share = 1 - PaperFlip.dip;
    final stage = await _pump(
      tester,
      drawn: Matrix4.diagonal3Values(share, share, 1),
    );
    stage.value = 2;
    await tester.pump();
    final rect = tester.getRect(_flying);
    expect(rect.center, const Offset(160, 210));
    expect(rect.width, moreOrLessEquals(300 * share));
    expect(rect.height, moreOrLessEquals(400 * share));
  });
}
