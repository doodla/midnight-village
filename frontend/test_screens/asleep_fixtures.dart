import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/sleep/table_sleep_provider.dart';
import 'package:midnight_village/features/game/presentation/shell/asleep_cover.dart';

import 'end_fixtures.dart';
import 'table_fixtures.dart';

// A table nobody has touched for long, as the server says so: the page dim
// and still, "Tap to wake" on the main button's place (`AsleepCover`).

Future<void> _asleep(WidgetTester tester) async {
  ProviderScope.containerOf(
    tester.element(find.byType(AsleepCover)),
  ).read(tableSleepProvider).saidByLine();
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> pumpTableAsleep(WidgetTester tester) async {
  await pumpTableHost(tester);
  await _asleep(tester);
}

Future<void> pumpTableGuestAsleep(WidgetTester tester) async {
  await pumpTableGuest(tester);
  await _asleep(tester);
}

Future<void> pumpResultsAsleep(WidgetTester tester) async {
  await pumpResultsAt(tester, viewer: 'Ana');
  await _asleep(tester);
}

Future<void> pumpResultsGuestAsleep(WidgetTester tester) async {
  await pumpResultsAt(tester, viewer: 'Ben');
  await _asleep(tester);
}
