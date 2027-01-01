import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart'
    show myTableProvider;

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// Who is host moves while a phone shows the table: Ben stands in for Ana, has
// 03 open, and she is back. However his phone learns it, 03 closes and 02
// names her; only a phone whose own part changed asks where it sits.

/// The table's slow poll out of the way: it would heal what is tested.
const _noPoll = HealTiming(tablePoll: Duration(hours: 1));

Map<String, dynamic> _hostedBy(String name) {
  final body = v2Lobby('detail_auto_deck_5');
  return withValues(body, {
    'host': {'id': memberId(body, name), 'display_name': name},
    'original_host_id': memberId(body, 'Ana'),
    'is_acting_host': name != 'Ana',
  });
}

final _dealt = recordedMe('me_look_stage')['game_id'] as String;

String _lobby(TableSetup s) => '/lobbies/${s.code}/';

int _asked(TableSetup s) => s.count('GET', '/me/table/');

/// [drops]: the lobby's socket can be dropped; else its events are numbered as
/// the server's.
Future<TableSetup> _table(
  WidgetTester tester, {
  required String viewer,
  required String host,
  bool drops = false,
}) async {
  final s = await TableSetup.pump(
    tester,
    lobby: _hostedBy(host),
    viewer: viewer,
    healTiming: _noPoll,
    reconnectingSocket: drops,
  );
  s.answerPatch(_hostedBy(host));
  return s;
}

Future<void> _press(WidgetTester tester, TableSetup s, String words) async {
  await tester.ensureVisible(find.text(words).last);
  await tester.pump();
  await pressLikeAFinger(tester, find.text(words).last);
  await s.settle(tester);
}

/// Ben, the stand-in, with 03 open.
Future<TableSetup> _benOn03(WidgetTester tester, {bool drops = false}) async {
  final s = await _table(tester, viewer: 'Ben', host: 'Ben', drops: drops);
  await _press(tester, s, TableCopy.editDeck);
  expect(find.byType(DeckScreen), findsOneWidget);
  return s;
}

Map<String, dynamic> _hostChanged(TableSetup s, String name) => {
  ...ContractSamples.map('ws/lobby/host_changed_handover'),
  'host_id': memberId(s.lobby!, name),
  'host_name': name,
  'original_host_id': memberId(s.lobby!, 'Ana'),
  'reason': name == 'Ana' ? 'returned' : 'handover',
};

Map<String, dynamic> _update(Map<String, dynamic> body) =>
    withValues(ContractSamples.map('ws/lobby/lobby_update'), {'data': body});

/// The server makes [name] the host and says so.
void _hosts(TableSetup s, String name) {
  s
    ..serverAt(_hostedBy(name))
    ..event(_hostChanged(s, name));
}

/// `/me/table/` has failed until its waits are long, and the next has begun.
Future<void> _whereFailsAndWaits(WidgetTester tester, TableSetup s) async {
  s.http.answer('GET', '/me/table/', 'Server Error', status: 503);
  s.container(tester).invalidate(myTableProvider);
  for (var i = 0; i < 25; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  for (final asked = _asked(s); _asked(s) == asked;) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// 02 as any guest of Ana's has it: her name the loudest line, nothing of the
/// host's.
void _guestOf02(WidgetTester tester) {
  expect(find.byType(DeckScreen), findsNothing);
  expect(find.byType(AtTableScreen), findsOneWidget);
  expect(
    find.text(TableCopy.hostDeals.fill({'host': 'Ana'})).hitTestable(),
    findsOneWidget,
  );
  expect(find.text(TableCopy.editDeck), findsNothing);
  expect(find.text(TableCopy.start), findsNothing);
  expect(said(BannerCopy.notSent), findsNothing);
}

void main() {
  group('The host is back while the stand-in has 03 open: 02, naming her', () {
    testWidgets('told by host_changed', (tester) async {
      final s = await _benOn03(tester);
      _hosts(s, 'Ana');
      await s.settle(tester);
      _guestOf02(tester);
      await s.close(tester);
    });

    testWidgets('told by a lobby_update alone', (tester) async {
      final s = await _benOn03(tester);
      final now = _hostedBy('Ana');
      s
        ..serverAt(now)
        ..event(_update(now));
      await s.settle(tester);
      _guestOf02(tester);
      await s.close(tester);
    });

    testWidgets('told by the lobby read as his own line comes back', (
      tester,
    ) async {
      final s = await _benOn03(tester, drops: true);
      await s.dropLobbySocket();
      s.serverAt(_hostedBy('Ana'));
      final read = s.count('GET', _lobby(s));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await s.settle(tester);
      expect(s.count('GET', _lobby(s)), greaterThan(read));
      _guestOf02(tester);
      await s.close(tester);
    });

    testWidgets('told by a change of his that is refused', (tester) async {
      final s = await _benOn03(tester);
      s
        ..serverAt(_hostedBy('Ana'))
        ..answerPatch({'detail': 'Only the host can do that.'}, status: 403);
      await _press(tester, s, DeckCopy.chips.last);
      _guestOf02(tester);
      expect(s.patches, hasLength(1));
      expect(find.text(DeckCopy.chips.last), findsNothing);
      await s.close(tester);
    });

    testWidgets('with where he sits being read and not answered', (
      tester,
    ) async {
      final s = await _benOn03(tester);
      final held = s.http.hold(method: 'GET', path: '/me/table/');
      _hosts(s, 'Ana');
      await s.settle(tester);
      _guestOf02(tester);
      held.releaseAll();
      await s.close(tester);
    });
  });

  testWidgets('a card read over 03 closes with it', (tester) async {
    final s = await _benOn03(tester);
    await tester.longPress(find.byType(RoleCard).first);
    await s.settle(tester);
    expect(find.byType(RoleSheetBody), findsOneWidget);
    _hosts(s, 'Ana');
    await s.settle(tester);
    expect(find.byType(RoleSheetBody), findsNothing);
    _guestOf02(tester);
    await s.close(tester);
  });

  testWidgets('a change still being sent as the host is back: what waited '
      'behind it is not sent, and her deck shows', (tester) async {
    final s = await _benOn03(tester);
    final out = s.http.hold(method: 'PATCH', path: _lobby(s));
    await _press(tester, s, DeckCopy.chips.first);
    await _press(tester, s, DeckCopy.chips.last);
    expect(s.patches, hasLength(1));
    s.answerPatch({'detail': 'Only the host can do that.'}, status: 403);
    _hosts(s, 'Ana');
    final hers = withValues(_hostedBy('Ana'), {
      for (final key in ['settings', 'deck_cards', 'deck_preview'])
        key: v2Lobby('detail_auto_deck_9')[key],
    });
    s
      ..serverAt(hers)
      ..event(_update(hers));
    await s.settle(tester);
    _guestOf02(tester);

    out.releaseAll();
    await s.settle(tester);
    _guestOf02(tester);
    expect(s.patches, hasLength(1), reason: 'nothing more goes as the host');
    expect(find.text(DeckCopy.chips.last), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the stand-in hosts once more: on 02, not back on a deck he '
      'did not open', (tester) async {
    final s = await _benOn03(tester);
    _hosts(s, 'Ana');
    await s.settle(tester);
    _hosts(s, 'Ben');
    await s.settle(tester);
    expect(find.byType(DeckScreen), findsNothing);
    await _press(tester, s, TableCopy.editDeck);
    expect(find.byType(DeckScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a guest who becomes the host on 02 can open 03, after one '
      'question', (tester) async {
    final s = await _table(tester, viewer: 'Ben', host: 'Ana');
    final asked = _asked(s);
    _hosts(s, 'Ben');
    s.event(_update(s.lobby!));
    await s.settle(tester);
    expect(_asked(s) - asked, 1);
    await _press(tester, s, TableCopy.editDeck);
    expect(find.byType(DeckScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a guest who becomes the host with an older question still out: '
      'he can open 03 at once, and the old answer changes nothing', (
    tester,
  ) async {
    final s = await _table(tester, viewer: 'Ben', host: 'Ana');
    final old = s.http.hold(method: 'GET', path: '/me/table/');
    s.container(tester).invalidate(myTableProvider);
    await tester.pump();
    expect(old.length, 1);
    s.http.stopHolding(method: 'GET', path: '/me/table/');
    final asked = _asked(s);
    _hosts(s, 'Ben');
    s.event(_update(s.lobby!));
    await tester.pump();
    await tester.pump();
    await _press(tester, s, TableCopy.editDeck);
    expect(find.byType(DeckScreen), findsOneWidget);
    expect(_asked(s) - asked, 1);
    old.releaseAll();
    await s.settle(tester);
    expect(find.byType(DeckScreen), findsOneWidget);
    expect(_asked(s) - asked, 1);
    await s.close(tester);
  });

  testWidgets('newer news of the same host does not start the question again', (
    tester,
  ) async {
    final s = await _table(tester, viewer: 'Ben', host: 'Ana');
    final asked = _asked(s);
    final out = s.http.hold(method: 'GET', path: '/me/table/');
    _hosts(s, 'Ben');
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      s.event(_update(s.lobby!));
      await tester.pump();
    }
    expect(_asked(s) - asked, 1);
    out.releaseAll();
    await s.settle(tester);
    expect(_asked(s) - asked, 1);
    await _press(tester, s, TableCopy.editDeck);
    expect(find.byType(DeckScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the host is back while where the stand-in sits failed to be '
      'read and waits for its next try: 03 closes, asked once, at once', (
    tester,
  ) async {
    final s = await _benOn03(tester);
    await _whereFailsAndWaits(tester, s);
    final asked = _asked(s);
    _hosts(s, 'Ana');
    await tester.pump(const Duration(milliseconds: 1));
    expect(_asked(s) - asked, 1);
    await s.settle(tester);
    _guestOf02(tester);
    expect(_asked(s) - asked, 1);
    await s.close(tester);
  });

  testWidgets('a lobby sends the read that waits for its next try, and the '
      'host is back before it lands: another replaces it, and 03 closes', (
    tester,
  ) async {
    final s = await _benOn03(tester);
    await _whereFailsAndWaits(tester, s);
    final asked = _asked(s);
    final old = s.http.hold(method: 'GET', path: '/me/table/');
    s.event(
      _update(withValues(s.lobby!, {'rev': (s.lobby!['rev'] as int) + 1})),
    );
    await tester.pump(const Duration(milliseconds: 1));
    expect(_asked(s) - asked, 1, reason: 'the one that waited');
    s.http.stopHolding(method: 'GET', path: '/me/table/');
    _hosts(s, 'Ana');
    await tester.pump(const Duration(milliseconds: 1));
    expect(_asked(s) - asked, 2, reason: 'the one out cannot know');
    await s.settle(tester);
    _guestOf02(tester);
    old.releaseAll();
    await s.settle(tester);
    _guestOf02(tester);
    expect(_asked(s) - asked, 2);
    await s.close(tester);
  });

  testWidgets('a guest who stays one, with a question out, asks no other', (
    tester,
  ) async {
    final s = await _table(tester, viewer: 'Cleo', host: 'Ben');
    final out = s.http.hold(method: 'GET', path: '/me/table/');
    s.container(tester).invalidate(myTableProvider);
    await tester.pump();
    final asked = _asked(s);
    _hosts(s, 'Ana');
    await tester.pump();
    out.releaseAll();
    await s.settle(tester);
    _guestOf02(tester);
    expect(_asked(s), asked);
    await s.close(tester);
  });

  testWidgets('the table was told before the host moved, the first lobby read '
      'after, its line never open: asked again, and he can open 03', (
    tester,
  ) async {
    var asked = 0;
    final s = await TableSetup.pump(
      tester,
      lobby: _hostedBy('Ben'),
      viewer: 'Ben',
      healTiming: _noPoll,
      slowLobbySocket: true,
      before: (s) => s.http.answerEach(
        method: 'GET',
        path: '/me/table/',
        answer: (_) => s.http.answer(
          'GET',
          '/me/table/',
          serverMyTable(code: s.code, isHost: asked++ > 0),
        ),
      ),
    );
    expect(asked, 2);
    await _press(tester, s, TableCopy.editDeck);
    expect(find.byType(DeckScreen), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a guest who stays one asks nothing: the lobby has said it', (
    tester,
  ) async {
    final s = await _table(tester, viewer: 'Cleo', host: 'Ben');
    final asked = _asked(s);
    _hosts(s, 'Ana');
    s.event(_update(s.lobby!));
    await s.settle(tester);
    _guestOf02(tester);
    expect(_asked(s), asked);
    await s.close(tester);
  });

  testWidgets('the host is back while the stand-in\'s Leave is on its way: it '
      'lands, and he is off the table', (tester) async {
    final s = await _table(tester, viewer: 'Ben', host: 'Ben');
    final path = '/lobbies/${s.code}/leave/';
    s.http.answer('POST', path, ContractSamples.map('http/lobby/left'));
    final out = s.http.hold(method: 'POST', path: path);
    await _press(tester, s, CommonCopy.leave);
    await _press(tester, s, CommonCopy.leave);
    _hosts(s, 'Ana');
    await s.settle(tester);
    _guestOf02(tester);
    s.http.answer(
      'GET',
      '/me/table/',
      ContractSamples.map('http/lobby/my_table_none'),
    );
    out.releaseAll();
    await s.settle(tester);
    expect(find.text(JoinCopy.startTable), findsOneWidget);
    expect(s.count('POST', path), 1);
    await s.close(tester);
  });

  group('The host is back while the stand-in\'s Start is on its way', () {
    Future<(TableSetup, HeldReplies, String)> starting(
      WidgetTester tester, {
      required bool refused,
    }) async {
      final s = await _table(tester, viewer: 'Ben', host: 'Ben');
      final path = '/onuw/lobbies/${s.code}/start/';
      s.http.answer(
        'POST',
        path,
        refused
            ? {'detail': 'Only the host can do that.'}
            : ContractSamples.map('http/game/started_with_look'),
        status: refused ? 403 : 201,
      );
      final out = s.http.hold(method: 'POST', path: path);
      await _press(tester, s, TableCopy.start);
      return (s, out, path);
    }

    testWidgets('refused: a guest on 02, and it is not sent again', (
      tester,
    ) async {
      final (s, out, path) = await starting(tester, refused: true);
      _hosts(s, 'Ana');
      await s.settle(tester);
      out.releaseAll();
      await s.settle(tester);
      s.networkBack();
      await s.settle(tester);
      _guestOf02(tester);
      expect(s.count('POST', path), 1);
      await s.close(tester);
    });

    testWidgets('it had landed: in the game', (tester) async {
      final (s, out, _) = await starting(tester, refused: false);
      s.answerGame(recordedMe('me_look_stage'));
      _hosts(s, 'Ana');
      await s.settle(tester);
      out.releaseAll();
      await s.settle(tester);
      expect(find.byType(AtTableScreen), findsNothing);
      expect(find.byType(DeckScreen), findsNothing);
      expect(s.count('GET', '/onuw/games/$_dealt/me/'), greaterThan(0));
      await s.close(tester);
    });
  });
}
