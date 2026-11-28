import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/card_flight.dart';

/// A card flies only from the screen shown just before the one it lands on:
/// with a screen between them (05 between 04 and the board), it is simply
/// in its place. The take-off stays in the tree throughout, as a leaving
/// screen does in the shell's switcher.
Widget _app(ValueNotifier<int> stage) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(400, 800)),
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (_) => ValueListenableBuilder(
            valueListenable: stage,
            builder: (_, at, _) => _Stages(stage: at),
          ),
        ),
      ],
    ),
  ),
);

class _Stages extends StatelessWidget {
  const _Stages({required this.stage});

  final int stage;

  @override
  Widget build(BuildContext context) => CardFlight<int>(
    stage: stage,
    child: Stack(
      children: [
        const Positioned(
          left: 10,
          top: 10,
          width: 300,
          height: 400,
          child: CardFlightFrom(
            tag: CardFlightTag.own,
            child: CardFlightPicture(child: SizedBox.expand()),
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

Future<ValueNotifier<int>> _pump(WidgetTester tester) async {
  final stage = ValueNotifier(0);
  addTearDown(stage.dispose);
  await tester.pumpWidget(_app(stage));
  return stage;
}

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
}
