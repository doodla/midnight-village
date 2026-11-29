import 'package:flutter_test/flutter_test.dart';

import '../test/helpers/mock_http_client.dart';
import '../test/helpers/table_setup.dart';

// The app opened by a player: the opening while their seat is read, then the
// screen that takes its place (the settled rule judges the swap).

/// A player back after a game opens the app: the opening while their seat
/// is read, then 01 crossfades in where it stood (the picture and the title
/// do not move).
Future<void> pumpJoinReturningOpened(WidgetTester tester) =>
    _openedFrom(tester, '/');

/// The same from a table's link: the opening, then 01 with "Join".
Future<void> pumpJoinLinkOpened(WidgetTester tester) =>
    _openedFrom(tester, '/join/V9YC2J');

Future<void> _openedFrom(WidgetTester tester, String route) async {
  late HeldReplies table;
  final setup = await TableSetup.pump(
    tester,
    signedInAs: 'Ben',
    lastWon: false,
    route: route,
    timesOut: false,
    settle: false,
    before: (s) => table = s.http.hold(method: 'GET', path: '/me/table/'),
  );
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  table.releaseAll();
  await setup.settle(tester);
}
