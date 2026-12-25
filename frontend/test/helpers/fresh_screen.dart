import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';

import 'art_decoded.dart';
import 'rebuilt_for_nothing.dart';

// Whether the screen up is what its game says now. A part that hears less than
// it shows goes stale, and nothing else would tell: so the screen as the game
// built it, part by part, is held against one that kept nothing.

/// One render object of a screen: what it is, what it shows by itself, and
/// what is read aloud of it.
typedef Drawn = (String what, List<Object?> shows, String heard);

/// All [shell] draws and says, in order, wherever it stands itself. An empty
/// box is nothing (the place a faded tag left); [but]: what is passed over.
List<Drawn> _drawnBy(Element shell, {Type? but}) {
  final drawn = <Drawn>[];
  void walk(Element at) {
    if (at.widget.runtimeType == but) return;
    final empty =
        at.widget is SizedBox && at.renderObject?.paintBounds == Rect.zero;
    if (shownBy(at, at.widget) case (_, final shows)? when !empty) {
      drawn.add((
        '${at.widget.runtimeType}',
        shows,
        at is RenderObjectElement ? _heard(at.renderObject) : '',
      ));
    }
    at.visitChildren(walk);
  }

  shell.visitChildren(walk);
  final (what, shows, heard) = drawn.first;
  return [(what, shows.sublist(1), heard), ...drawn.skip(1)];
}

/// [shows] with a cut shape that cannot say it is the same (no `==`) as the
/// outline it cuts.
List<Object?> _drawnOut(List<Object?> shows) => [
  for (final one in shows)
    if (one case ShapeDecoration(:final shape)) ...[
      one.color,
      one.gradient,
      one.image,
      ...?one.shadows,
      shape.runtimeType,
      ..._outline(shape),
    ] else
      one,
];

List<Object?> _outline(ShapeBorder shape) {
  final path = shape.getOuterPath(const Rect.fromLTWH(0, 0, 100, 100));
  return [
    path.getBounds(),
    for (final line in path.computeMetrics()) line.length,
  ];
}

String _heard(RenderObject object) {
  final node = object.debugSemantics;
  if (node == null) return '';
  final d = node.getSemanticsData();
  return '"${d.label}" "${d.value}" "${d.hint}" "${d.tooltip}" '
      '${d.flagsCollection.toStrings()} '
      '${[for (final a in SemanticsAction.values)
        if (d.hasAction(a)) a.name]}';
}

/// Where [now] differs from [fresh]; empty: the same screen.
List<String> apart(List<Drawn> now, List<Drawn> fresh) {
  final all = <String>[
    if (now.length != fresh.length)
      '${now.length} parts, ${fresh.length} when built afresh',
  ];
  for (var i = 0; i < now.length && i < fresh.length; i++) {
    final (what, shows, heard) = now[i];
    final (freshWhat, freshShows, freshHeard) = fresh[i];
    if (what != freshWhat) {
      String near(List<Drawn> of) => [
        for (final (what, shows, _) in of.skip(i > 6 ? i - 6 : 0).take(12))
          '$what $shows',
      ].join(', ');
      return all
        ..add('part $i: $what, afresh $freshWhat')
        ..add(near(now))
        ..add('    afresh ${near(fresh)}');
    }
    if (shows.length != freshShows.length ||
        !alikeShown(_drawnOut(shows), _drawnOut(freshShows))) {
      all.add('$what: $shows\n    afresh $freshShows');
    }
    if (heard != freshHeard) {
      all.add('$what says $heard\n    afresh $freshHeard');
    }
  }
  return all;
}

/// The screen up, as it is drawn and read aloud.
List<Drawn> screenDrawn(WidgetTester tester) => _drawnBy(_shell(tester));

/// What [of] draws, all but its clock, which counts by itself.
List<Drawn> drawnBesideClock(WidgetTester tester, Finder of) =>
    _drawnBy(tester.element(of), but: ClockBanner);

/// What a finger opens on the screen up, each card and note held in turn.
Future<List<Drawn>> heldOpen(WidgetTester tester) async {
  final open = <Drawn>[];
  final holds = find.byType(HoldToReveal);
  for (var i = 0; i < holds.evaluate().length; i++) {
    final finger = await tester.startGesture(tester.getCenter(holds.at(i)));
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    open.addAll(screenDrawn(tester));
    await finger.up();
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  return open;
}

Element _shell(WidgetTester tester) => tester.element(
  find.byWidgetPredicate((w) => w is TableShell && w.key != _twin),
);

const _twin = Key('the screen from scratch');

/// Every part built again where it stands, nothing kept: the screen must not
/// change by a word, a picture, a place or a colour, at once or as it comes to
/// rest: a card stale in what it eases to (a dimming) starts only now. [when]
/// names the moment, [settle] lets the screen come to rest.
Future<void> expectFresh(
  WidgetTester tester,
  String when,
  Future<void> Function() settle,
) async {
  await settle();
  final before = screenDrawn(tester);
  final besideClock = _drawnBy(_shell(tester), but: ClockBanner);
  tester.binding.buildOwner!.reassemble(tester.binding.rootElement!);
  await tester.pump();
  final stale = 'Stale after "$when": a part hears less than it shows.';
  expect(apart(before, screenDrawn(tester)), isEmpty, reason: stale);
  await settle();
  expect(
    apart(besideClock, _drawnBy(_shell(tester), but: ClockBanner)),
    isEmpty,
    reason: stale,
  );
}

/// The same game pumped from scratch over the screen, as a phone that opens
/// the app now has it: the two must be the same, once still. [settle] lets it
/// come to rest.
Future<void> expectAsFromScratch(
  WidgetTester tester,
  String when,
  Future<void> Function() settle,
) async {
  final twin = OverlayEntry(builder: (_) => const TableShell(key: _twin));
  Overlay.of(_shell(tester)).insert(twin);
  await settle();
  await loadPictures(tester);
  final now = screenDrawn(tester);
  final fresh = _drawnBy(tester.element(find.byKey(_twin)));
  twin
    ..remove()
    ..dispose();
  await tester.pump();
  expect(
    apart(now, fresh),
    isEmpty,
    reason:
        'After "$when" the screen is not the one its game gives a phone '
        'that opens it now.',
  );
}
