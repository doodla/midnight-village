import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';

import 'mock_http_client.dart';
import 'table_setup.dart';

/// The table [setup] is at, as a server that knows the night's extra time
/// sends it: [seconds] among the lengths, 0 to 60 among their ranges. The
/// recorded lobbies are of a server that does not know the key yet, so the
/// answer is marked off contract; once a recorded lobby carries it, that
/// sample takes this helper's place.
Future<void> serveExtraTime(
  WidgetTester tester,
  TableSetup setup, {
  int seconds = 10,
}) async {
  const key = 'night_extra_seconds';
  final body = setup.lobby!;
  (body['lengths'] as Map<String, dynamic>)[key] = seconds;
  (body['length_ranges'] as Map<String, dynamic>)[key] = [0, 60];
  final code = setup.code;
  setup.http.answer('GET', '/lobbies/$code/', body, offContract: true);
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  );
  unawaited(container.read(lobbyProvider(code).notifier).refreshLobby());
  await setup.settle(tester);
}
