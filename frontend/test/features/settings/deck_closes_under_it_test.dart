import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/contract/server_json.dart';
import '../../helpers/finger.dart';
import '../../helpers/table_setup.dart';

// Ben stands in for Ana and has the settings open over 03 as she comes back:
// 03 closes under the sheet, which stays as it does over any screen that
// changes, and 02 has the cog where 03 had it.

Map<String, dynamic> _hostedBy(String name) {
  final body = v2Lobby('detail_auto_deck_5');
  return withValues(body, {
    'host': {'id': memberId(body, name), 'display_name': name},
    'original_host_id': memberId(body, 'Ana'),
    'is_acting_host': name != 'Ana',
  });
}

void main() {
  final cog = find.byType(SettingsOpener);
  final sheet = find.byType(SettingsSheet);

  testWidgets('03 closes under the open settings: one sheet over 02, and '
      'Close leaves 02 naming the host, with its cog', (tester) async {
    final s = await TableSetup.pump(
      tester,
      lobby: _hostedBy('Ben'),
      viewer: 'Ben',
      healTiming: const HealTiming(tablePoll: Duration(hours: 1)),
      reconnectingSocket: false,
    );
    await tester.ensureVisible(find.text(TableCopy.editDeck).last);
    await tester.pump();
    await pressLikeAFinger(tester, find.text(TableCopy.editDeck).last);
    await s.settle(tester);
    expect(find.byType(DeckScreen), findsOneWidget);
    final at = tester.getRect(cog);
    await pressLikeAFinger(tester, cog);
    await s.settle(tester);
    expect(sheet, findsOneWidget);

    final lobby = s.lobby!;
    s
      ..serverAt(_hostedBy('Ana'))
      ..event({
        ...ContractSamples.map('ws/lobby/host_changed_handover'),
        'host_id': memberId(lobby, 'Ana'),
        'host_name': 'Ana',
        'original_host_id': memberId(lobby, 'Ana'),
        'reason': 'returned',
      });
    await s.settle(tester);
    expect(find.byType(DeckScreen), findsNothing);
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(sheet, findsOneWidget);
    expect(cog.hitTestable(), findsOneWidget);
    expect(tester.getRect(cog), at);

    await pressLikeAFinger(
      tester,
      find.widgetWithText(PrimaryButton, RoleSheetCopy.close),
    );
    await s.settle(tester);
    expect(sheet, findsNothing);
    expect(
      find.text(TableCopy.hostDeals.fill({'host': 'Ana'})).hitTestable(),
      findsOneWidget,
    );
    expect(find.text(TableCopy.editDeck), findsNothing);
    expect(cog.hitTestable(), findsOneWidget);
    expect(tester.getRect(cog), at);
    await s.close(tester);
  });
}
