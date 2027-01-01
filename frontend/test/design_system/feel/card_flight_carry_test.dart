// The carry of a declared change (`PhaseChange.carries`), played by
// `CardFlight` on toy screens: the path from where a card is drawn to where it
// lands and the size it takes, face down with no face shown in any frame,
// many cards to one place and one to many, a carry beat that starts late in
// the change, no flight where none is declared, the next change landing a card
// in the air, and no flight with reduce motion.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/card_flight.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';

const _ms = Duration(milliseconds: 1);

/// Stage 0 draws the cards where they take off, from then on; from stage 1
/// the places they land are drawn too. A card's face says its tag; what flies
/// is its back.
class _Toy extends StatelessWidget {
  const _Toy({
    required this.stage,
    required this.change,
    required this.from,
    required this.to,
  });

  final int stage;
  final PhaseChange change;
  final Map<Object, Rect> from;
  final Map<Object, Rect> to;

  @override
  Widget build(BuildContext context) => CardFlight<int>(
    stage: stage,
    changeBetween: (_, _) => change,
    child: Stack(
      children: [
        for (final MapEntry(key: tag, value: rect) in from.entries)
          Positioned.fromRect(
            rect: rect,
            child: CardFlightFrom(
              tag: tag,
              child: CardFlightPicture(child: Text('face $tag')),
            ),
          ),
        if (stage >= 1)
          for (final MapEntry(key: tag, value: rect) in to.entries)
            Positioned.fromRect(
              rect: rect,
              child: CardFlightTo(
                tag: tag,
                flying: (_) => const Text('back'),
                child: CardFlightPicture(child: Text('face $tag')),
              ),
            ),
      ],
    ),
  );
}

Widget _app(
  ValueNotifier<int> stage,
  PhaseChange change, {
  required Map<Object, Rect> from,
  required Map<Object, Rect> to,
  bool still = false,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(size: const Size(400, 800), disableAnimations: still),
    child: Overlay(
      initialEntries: [
        OverlayEntry(
          builder: (_) => ValueListenableBuilder(
            valueListenable: stage,
            builder: (_, at, _) =>
                _Toy(stage: at, change: change, from: from, to: to),
          ),
        ),
      ],
    ),
  ),
);

PhaseChange _carry(List<Carry> carries, {Duration at = Duration.zero}) =>
    PhaseChange(
      'carry',
      beats: [Beat.carry(at: at, length: Motion.carry)],
      carries: carries,
    );

const _own = {'own': Rect.fromLTWH(10, 10, 300, 400)};
const _you = {'own': Rect.fromLTWH(20, 600, 90, 120)};

/// From stage 0 to stage 1, at the first frame of the change.
Future<ValueNotifier<int>> _go(
  WidgetTester tester,
  PhaseChange change, {
  Map<Object, Rect> from = _own,
  Map<Object, Rect> to = _you,
  bool still = false,
}) async {
  final stage = ValueNotifier(0);
  addTearDown(stage.dispose);
  await tester.pumpWidget(
    _app(stage, change, from: from, to: to, still: still),
  );
  stage.value = 1;
  await tester.pump();
  return stage;
}

Finder get _flying => find.byKey(CardFlight.flyingKey);

/// Whether [element] is painted: nothing above it leaves it out.
bool _painted(Element element) {
  RenderObject child = element.renderObject!;
  for (var parent = child.parent; parent != null; parent = parent.parent) {
    if (!parent.paintsChild(child)) return false;
    child = parent;
  }
  return true;
}

/// The faces of [tag] painted now.
int _faces(String tag) =>
    find.text('face $tag').evaluate().where(_painted).length;

void main() {
  testWidgets(
    'carry: the card goes from where it is drawn to where it '
    'lands, shrinking to its size there, face down; no frame shows its face',
    (tester) async {
      await _go(tester, _carry(const [Carry('own', 'own')]));
      expect(tester.getRect(_flying), _own['own']);
      expect(
        find.descendant(of: _flying, matching: find.text('back')),
        findsOne,
      );
      final widths = <double>[];
      final tops = <double>[];
      while (_flying.evaluate().isNotEmpty) {
        expect(
          _faces('own'),
          0,
          reason: 'a face drawn while the card is in the air',
        );
        widths.add(tester.getRect(_flying).width);
        tops.add(tester.getRect(_flying).top);
        await tester.pump(_ms * 16);
      }
      expect(
        widths,
        orderedEquals(<double>[...widths]..sort((a, b) => b.compareTo(a))),
      );
      expect(tops, orderedEquals([...tops]..sort()));
      expect(widths.last, lessThan(120));
      final landed = find.text('face own').last;
      expect(tester.getRect(landed).topLeft, _you['own']!.topLeft);
    },
  );

  testWidgets('many to one: each card from its own place, gathering where '
      'they land', (tester) async {
    const from = {
      'a': Rect.fromLTWH(10, 10, 100, 140),
      'b': Rect.fromLTWH(250, 10, 100, 140),
    };
    const to = {'pile': Rect.fromLTWH(150, 600, 90, 120)};
    await _go(
      tester,
      _carry(const [Carry('a', 'pile'), Carry('b', 'pile')]),
      from: from,
      to: to,
    );
    final other = find.byKey(const ValueKey(('card-flight', 0)));
    expect(tester.getRect(_flying), from['a']);
    expect(tester.getRect(other), from['b']);
    await tester.pump();
    await tester.pump(Motion.carry - _ms * 16);
    expect(
      (tester.getCenter(_flying) - tester.getCenter(other)).distance,
      lessThan(20),
      reason: 'gathered',
    );
    await tester.pump(_ms * 40);
    await tester.pump();
    expect(_flying, findsNothing);
    expect(other, findsNothing);
  });

  testWidgets('one to many: the card is dealt to each place', (tester) async {
    const from = {'deck': Rect.fromLTWH(150, 10, 100, 140)};
    const to = {
      'p1': Rect.fromLTWH(10, 600, 90, 120),
      'p2': Rect.fromLTWH(300, 600, 90, 120),
    };
    await _go(
      tester,
      _carry(const [Carry('deck', 'p1'), Carry('deck', 'p2')]),
      from: from,
      to: to,
    );
    expect(_flying, findsNWidgets(2));
    for (final flight in _flying.evaluate()) {
      expect(tester.getRect(find.byWidget(flight.widget)), from['deck']);
    }
    await tester.pump();
    await tester.pump(Motion.carry + _ms * 40);
    await tester.pump();
    expect(_flying, findsNothing);
    expect(_faces('p1'), 1, reason: 'the card in each place');
    expect(_faces('p2'), 1);
  });

  testWidgets('a carry beat later in the change: the card waits where it is '
      'drawn until its beat, then flies', (tester) async {
    const at = Duration(milliseconds: 100);
    await _go(tester, _carry(const [Carry('own', 'own')], at: at));
    await tester.pump();
    await tester.pump(at - _ms * 10);
    expect(tester.getRect(_flying), _own['own'], reason: 'not yet');
    await tester.pump(_ms * 60);
    expect(tester.getRect(_flying), isNot(_own['own']), reason: 'flying');
    await tester.pump(Motion.carry);
    await tester.pump();
    expect(_flying, findsNothing);
  });

  testWidgets('no carry declared: no flight, the card is in its place', (
    tester,
  ) async {
    await _go(tester, PhaseChange.crossfade);
    expect(_flying, findsNothing);
    expect(_faces('own'), 2, reason: 'where it was and where it is');
  });

  testWidgets('the next change lands the card in the air at once', (
    tester,
  ) async {
    final stage = await _go(tester, _carry(const [Carry('own', 'own')]));
    await tester.pump(_ms * 50);
    expect(_flying, findsOneWidget);
    stage.value = 2;
    await tester.pump();
    expect(_flying, findsNothing);
    expect(_faces('own'), 1, reason: 'landed: drawn where it lands');
  });

  testWidgets('reduce motion: no flight, the card is in its place', (
    tester,
  ) async {
    await _go(tester, _carry(const [Carry('own', 'own')]), still: true);
    expect(_flying, findsNothing);
    expect(_faces('own'), 2, reason: 'where it was and where it is');
  });
}
