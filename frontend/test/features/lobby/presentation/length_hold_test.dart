import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/value_stepper.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/table_setup.dart';

// A length on 03: a tap is one step; a held sign runs on by itself, on the
// phone alone, and what it stops at is sent once.

void main() {
  test('a length goes in bigger steps the longer it is, up and down by the '
      'same stops', () {
    final stops = [0];
    while (stops.last < 3600) {
      stops.add(Length.up(stops.last, 3600));
    }
    expect(stops, containsAllInOrder([55, 60, 75, 90, 105, 120, 150, 180]));
    expect(
      stops,
      containsAllInOrder([180, 240, 300, 600, 720, 900, 1200, 3600]),
    );
    final back = [3600];
    while (back.last > 0) {
      back.add(Length.down(back.last, 0));
    }
    expect(back.reversed, stops);
    // A length between two stops goes to the next one.
    expect(Length.down(285, 0), 240);
    expect(Length.up(285, 3600), 300);
  });

  Future<TableSetup> open(WidgetTester tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: v2Lobby('created_with_defaults'),
      viewer: 'Ana',
    );
    await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
    await setup.settle(tester);
    await tester.ensureVisible(find.text(DeckCopy.talk));
    await setup.settle(tester);
    setup.http.hold(method: 'PATCH', path: '/lobbies/R5ZD3H/');
    setup.answerPatch(ContractSamples.map('http/lobby/settings_deck_chip'));
    return setup;
  }

  Finder sign(IconData icon, [String row = DeckCopy.talk]) => find.descendant(
    of: find.ancestor(
      of: find.text(row),
      matching: find.byType(LabelledStepper),
    ),
    matching: find.byIcon(icon),
  );

  /// The talk's (or [row]'s) length as it stands on the page.
  String talk(WidgetTester tester, [String row = DeckCopy.talk]) => tester
      .widget<ValueStepper>(
        find.descendant(
          of: find.ancestor(
            of: find.text(row),
            matching: find.byType(LabelledStepper),
          ),
          matching: find.byType(ValueStepper),
        ),
      )
      .value;

  /// A finger down on [icon] until the run has begun: one step made.
  Future<TestGesture> hold(
    WidgetTester tester,
    IconData icon, [
    String row = DeckCopy.talk,
  ]) async {
    final finger = await tester.startGesture(tester.getCenter(sign(icon, row)));
    await tester.pump(kLongPressTimeout);
    await tester.pump();
    await tester.pump();
    return finger;
  }

  testWidgets('a tap is one step, sent at once', (tester) async {
    final setup = await open(tester);
    expect(talk(tester), '5 min');
    await pressLikeAFinger(tester, sign(Icons.remove));
    await setup.settle(tester);
    expect(talk(tester), '4 min');
    expect(setup.patches, [
      {'discussion_seconds': 240},
    ]);
    await setup.close(tester);
  });

  testWidgets('a held sign runs on until the finger lifts, and only the '
      'length it stops at is sent, once', (tester) async {
    final setup = await open(tester);
    final finger = await hold(tester, Icons.remove);
    expect(talk(tester), '4 min');
    await tester.pump(Motion.again);
    await tester.pump();
    expect(talk(tester), '3 min');
    await tester.pump(Motion.again);
    await tester.pump();
    expect(talk(tester), '2:30 min');
    expect(setup.patches, isEmpty);

    await finger.up();
    await tester.pump();
    expect(talk(tester), '2:30 min', reason: 'the old length never flashes');
    await setup.settle(tester);
    await tester.pump(Motion.again * 3);
    expect(talk(tester), '2:30 min');
    expect(setup.patches, [
      {'discussion_seconds': 150},
    ]);
    await setup.close(tester);
  });

  testWidgets('it stops at the end of the range, by itself', (tester) async {
    final setup = await open(tester);
    final finger = await hold(tester, Icons.remove);
    for (var i = 0; i < 40; i++) {
      await tester.pump(Motion.again);
    }
    expect(talk(tester), DeckCopy.noClock);
    expect(setup.patches, [
      {'discussion_seconds': 0},
    ]);
    await finger.up();
    await setup.settle(tester);
    expect(setup.patches, hasLength(1));
    await setup.close(tester);
  });

  testWidgets('it stops when the finger slides off or is taken away', (
    tester,
  ) async {
    for (final leave in <Future<void> Function(TestGesture)>[
      (finger) => finger.moveBy(const Offset(0, 60)),
      (finger) => finger.cancel(),
    ]) {
      final setup = await open(tester);
      final finger = await hold(tester, Icons.add);
      expect(talk(tester), '6 min');
      await leave(finger);
      await tester.pump(Motion.again * 4);
      await setup.settle(tester);
      expect(talk(tester), '6 min');
      expect(setup.patches, [
        {'discussion_seconds': 360},
      ]);
      await setup.close(tester);
    }
  });

  testWidgets('a scroll that starts on a sign changes nothing', (tester) async {
    final setup = await open(tester);
    final finger = await tester.startGesture(tester.getCenter(sign(Icons.add)));
    await finger.moveBy(const Offset(0, -40));
    await tester.pump(kLongPressTimeout * 3);
    await finger.up();
    await setup.settle(tester);
    expect(talk(tester), '5 min');
    expect(setup.patches, isEmpty);
    await setup.close(tester);
  });

  testWidgets('both signs of a length held: one run, sent once as the last '
      'finger lifts', (tester) async {
    final setup = await open(tester);
    final minus = await hold(tester, Icons.remove);
    final plus = await hold(tester, Icons.add);
    await minus.up();
    await tester.pump(Motion.again);
    await tester.pump();
    expect(setup.patches, isEmpty);
    final stood = talk(tester);
    await plus.up();
    await setup.settle(tester);
    expect(talk(tester), stood);
    expect(setup.patches, hasLength(1));
    await setup.close(tester);
  });

  testWidgets('two lengths held at once each run, and each is sent once', (
    tester,
  ) async {
    final setup = await open(tester);
    final one = await hold(tester, Icons.remove);
    final two = await hold(tester, Icons.add, DeckCopy.vote);
    final stood = [talk(tester), talk(tester, DeckCopy.vote)];
    expect(stood.first, isNot('5 min'));
    expect(stood.last, isNot('2 min'));
    expect(setup.patches, isEmpty);
    await one.up();
    await two.up();
    await setup.settle(tester);
    expect([talk(tester), talk(tester, DeckCopy.vote)], stood);
    // They go out one at a time: the first is still on its way.
    expect((setup.patches.single! as Map).keys, ['discussion_seconds']);
    await setup.close(tester);
  });

  testWidgets('the page left with a sign held keeps what it showed', (
    tester,
  ) async {
    final setup = await open(tester);
    final finger = await hold(tester, Icons.remove);
    expect(talk(tester), '4 min');
    await pressLikeAFinger(tester, find.text(DeckCopy.done));
    await setup.settle(tester);
    if (find.text(DeckCopy.headline).evaluate().isNotEmpty) {
      await pressLikeAFinger(tester, find.text(DeckCopy.done));
      await setup.settle(tester);
    }
    expect(find.text(DeckCopy.headline), findsNothing);
    expect(setup.patches, hasLength(1));
    await finger.up();
    await setup.settle(tester);
    expect(setup.patches, hasLength(1));
    await setup.close(tester);
  });

  testWidgets('rows laid out anew under the finger: the run is saved and the '
      'next tap counts', (tester) async {
    final setup = await open(tester);
    final finger = await hold(tester, Icons.remove);
    bool? beside() => tester
        .widgetList<LabelledStepper>(find.byType(LabelledStepper))
        .last
        .beside;
    expect(beside(), isTrue);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = Size(
      320 * tester.view.devicePixelRatio,
      tester.view.physicalSize.height,
    );
    addTearDown(tester.view.resetPhysicalSize);
    await setup.settle(tester);
    expect(beside(), isFalse);
    expect(setup.patches, hasLength(1));
    await finger.up();
    await setup.settle(tester);
    expect(setup.patches, hasLength(1));
    await setup.close(tester);
  });
}
