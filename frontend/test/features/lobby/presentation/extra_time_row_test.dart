import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/value_stepper.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/extra_time.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/still_screen.dart';
import '../../../helpers/table_setup.dart';

// 03's row for the seconds the night's second turn gives those who still owe
// a choice. The server's lobby carries the length beside the others; an older
// server's has none (`serveExtraTime`).

const _name = 'Extra time';
const _caption = 'To finish choosing';

/// 03 at a server whose table gives [extra] seconds; null: one that does not
/// know the length.
Future<TableSetup> _openDeck(WidgetTester tester, {int? extra}) async {
  final setup = await TableSetup.pump(
    tester,
    lobby: v2Lobby('created_with_defaults'),
    viewer: 'Ana',
  );
  await serveExtraTime(tester, setup, seconds: extra);
  // A wrong deck hides "Edit": the main button is the way in.
  final edit = find.text(TableCopy.editDeck);
  final way = edit.evaluate().isNotEmpty ? edit : find.byType(PrimaryButton);
  await tester.ensureVisible(way);
  await tester.pump();
  await pressLikeAFinger(tester, way);
  await tester.pumpAndSettle();
  expect(find.text(DeckCopy.headline), findsOneWidget);
  return setup;
}

LabelledStepper _row(WidgetTester tester) => tester
    .widgetList<LabelledStepper>(find.byType(LabelledStepper))
    .singleWhere((row) => row.label == _name);

void main() {
  testWidgets('the row stands right under Night, with its caption and the '
      "server's seconds", (tester) async {
    final setup = await _openDeck(tester, extra: 10);
    final names = [
      for (final row in tester.widgetList<LabelledStepper>(
        find.byType(LabelledStepper),
      ))
        row.label,
    ];
    expect(names, contains(_name));
    expect(names.indexOf(_name), names.indexOf(DeckCopy.night) + 1);
    expect(_row(tester).caption, _caption);
    expect(
      find.descendant(
        of: find.byWidget(_row(tester)),
        matching: find.text('10 s'),
      ),
      findsOneWidget,
    );
    await setup.close(tester);
  });

  testWidgets('a step sends the length at once; the most is the range the '
      'server gives', (tester) async {
    final setup = await _openDeck(tester, extra: 55);
    setup.http.hold(method: 'PATCH', path: '/lobbies/${setup.code}/');
    setup.answerPatch(ContractSamples.map('http/lobby/settings_deck_chip'));
    final more = find.descendant(
      of: find.byWidget(_row(tester)),
      matching: find.byIcon(Icons.add),
    );
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    final otherTimers = find.byWidgetPredicate(
      (w) =>
          w is LabelledStepper &&
          w.label != _name &&
          w.label != DeckCopy.players,
    );
    final others = tester.elementList(otherTimers).toSet();
    expect(others, isNotEmpty);
    final work = await recordWork(() async {
      await pressLikeAFinger(tester, more);
      await tester.pump(const Duration(milliseconds: 300));
    });
    expect(setup.patches, [
      {extraTimeKey: 60},
    ]);
    expect(_row(tester).stepper.onHigher, isNull, reason: '60 is the most');
    expect(tester.elementList(otherTimers).toSet(), others);
    expect(work.rebuilt.where(others.contains), isEmpty);
    await setup.close(tester);
  });

  testWidgets('at 0 the row reads "Off", and goes no lower', (tester) async {
    final setup = await _openDeck(tester, extra: 0);
    expect(
      find.descendant(
        of: find.byWidget(_row(tester)),
        matching: find.text(DeckCopy.off),
      ),
      findsOneWidget,
    );
    expect(_row(tester).stepper.onLower, isNull);
    expect(_row(tester).stepper.onHigher, isNotNull);
    await setup.close(tester);
  });

  testWidgets('a server that does not know the length: no row', (tester) async {
    final setup = await _openDeck(tester);
    expect(find.text(DeckCopy.night), findsOneWidget);
    expect(find.text(_name), findsNothing);
    expect(find.text(_caption), findsNothing);
    await setup.close(tester);
  });
}
