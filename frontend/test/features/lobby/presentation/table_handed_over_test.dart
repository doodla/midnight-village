import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/table_setup.dart';

// Ana's phone drops and Ben's is handed the table while 02 is up: his title
// goes, its room stays, and nothing he is looking at moves. The table back
// with Ana, her line stands in that room again.

Map<String, dynamic> _hostedBy(String name) {
  final body = v2Lobby('detail_auto_deck_5');
  return withValues(body, {
    'host': {'id': memberId(body, name), 'display_name': name},
    'original_host_id': memberId(body, 'Ana'),
    'is_acting_host': name != 'Ana',
  });
}

Future<TableSetup> _ben(
  WidgetTester tester, {
  required String host,
  required Size size,
  double textScale = 1,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return TableSetup.pump(
    tester,
    lobby: _hostedBy(host),
    viewer: 'Ben',
    textScale: textScale,
    healTiming: const HealTiming(tablePoll: Duration(hours: 1)),
    reconnectingSocket: false,
  );
}

Future<void> _hosts(WidgetTester tester, TableSetup s, String name) async {
  s
    ..serverAt(_hostedBy(name))
    ..event({
      ...ContractSamples.map('ws/lobby/host_changed_handover'),
      'host_id': memberId(s.lobby!, name),
      'host_name': name,
      'original_host_id': memberId(s.lobby!, 'Ana'),
      'reason': name == 'Ana' ? 'returned' : 'handover',
    });
  await s.settle(tester);
}

final _title = find.text(TableCopy.hostDeals.fill({'host': 'Ana'}));

/// Where what both a host and a guest see stands.
Map<String, double> _places(WidgetTester tester) => {
  for (final words in [TableCopy.scan, 'Ana', 'Cleo'])
    words: tester.getTopLeft(find.text(words).first).dy,
};

ScrollPosition _page(WidgetTester tester) => tester
    .stateList<ScrollableState>(find.byType(Scrollable))
    .map((s) => s.position)
    .reduce((a, b) => a.maxScrollExtent >= b.maxScrollExtent ? a : b);

void main() {
  for (final (size, textScale) in [
    (const Size(360, 560), 1.0),
    (const Size(360, 560), 2.0),
    (const Size(412, 915), 1.0),
  ]) {
    final at = '${size.width.toInt()}x${size.height.toInt()}, text $textScale';

    testWidgets('$at: handed the table and back, nothing on 02 moves', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final line = TableCopy.hostDeals.fill({'host': 'Ana'}).toString();
      final s = await _ben(
        tester,
        host: 'Ana',
        size: size,
        textScale: textScale,
      );
      _page(tester).jumpTo(_page(tester).maxScrollExtent / 2);
      await s.settle(tester);
      final before = _places(tester);
      expect(find.bySemanticsLabel(line), findsOneWidget);

      await _hosts(tester, s, 'Ben');
      expect(find.text(TableCopy.editDeck), findsOneWidget);
      expect(_places(tester), before);
      expect(find.bySemanticsLabel(line), findsNothing);

      await _hosts(tester, s, 'Ana');
      expect(find.text(TableCopy.editDeck), findsNothing);
      expect(_places(tester), before);
      expect(find.bySemanticsLabel(line), findsOneWidget);
      semantics.dispose();
      await s.close(tester);
    });

    testWidgets('$at: 02 opened by its host has no empty room', (tester) async {
      final guest = await _ben(
        tester,
        host: 'Ana',
        size: size,
        textScale: textScale,
      );
      final title = tester.getTopLeft(_title).dy;
      await guest.close(tester);

      final host = await _ben(
        tester,
        host: 'Ben',
        size: size,
        textScale: textScale,
      );
      expect(_title, findsNothing);
      final card = find.byWidgetPredicate(
        (w) => w is PaperCard && w.id == #join,
      );
      expect(tester.getTopLeft(card).dy, moreOrLessEquals(title, epsilon: 1));
      await host.close(tester);
    });
  }
}
