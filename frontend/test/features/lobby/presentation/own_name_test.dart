import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';
import 'package:midnight_village/features/lobby/presentation/own_name.dart';
import 'package:midnight_village/features/lobby/presentation/rename_sheet.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/from_sample.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/screen_sweep.dart';
import '../../../helpers/signed_in.dart';
import '../../../helpers/table_setup.dart';

// Whichever way a lobby reaches the phone, the player's account and the name
// saved here are the name the table has for them (`OwnName`).

Map<String, dynamic> _named(String name) =>
    v2Lobby('detail_auto_deck_5', rename: {'Ana': name});

String _path(TableSetup s) => '/lobbies/${s.code}/rename/';

final _sheet = find.byType(SheetScaffold);

Future<TableSetup> _atTable(WidgetTester tester, {bool sheet = true}) async {
  tester.view.devicePixelRatio = 1;
  sweepPhone(tester, sweepSizes.first);
  addTearDown(tester.view.reset);
  final s = await TableSetup.pump(
    tester,
    lobby: _named('Ana'),
    viewer: 'Ana',
    realAuth: true,
  );
  if (sheet) {
    unawaited(
      showRenameSheet(tester.element(find.text(TableCopy.start)), code: s.code),
    );
    await s.settle(tester);
  }
  return s;
}

/// [name] typed on the sheet and its one button tapped.
Future<void> _asks(WidgetTester tester, TableSetup s, String name) async {
  await tester.enterText(find.byType(EditableText), name);
  await tester.pump();
  await pressLikeAFinger(
    tester,
    find.descendant(of: _sheet, matching: find.byType(PrimaryButton)),
  );
  await s.settle(tester);
}

Future<void> _closes(WidgetTester tester, TableSetup s) async {
  await pressAtLikeAFinger(tester, const Offset(180, 20));
  await s.settle(tester);
  expect(_sheet, findsNothing);
}

Future<void> _leaves(WidgetTester tester, TableSetup s) async {
  s.http.answer(
    'POST',
    '/lobbies/${s.code}/leave/',
    ContractSamples.map('http/lobby/left'),
  );
  s.offTheTableOnceLeft(s.code);
  for (var press = 0; press < 2; press++) {
    await tester.ensureVisible(find.text(CommonCopy.leave).last);
    await tester.pump();
    await pressLikeAFinger(tester, find.text(CommonCopy.leave).last);
    await s.settle(tester);
  }
  await s.settle(tester);
  expect(find.byType(JoinScreen), findsOneWidget);
}

void _isNow(WidgetTester tester, TableSetup s, String name) {
  final account = switch (s.container(tester).read(authProvider)) {
    AuthAuthenticated(:final user) => user.displayName,
    _ => null,
  };
  expect(account, name, reason: 'the account');
  expect(s.saved['display_name'], name, reason: 'saved here');
  expect(s.saved['user_id'], '${s.viewerId}');
}

void main() {
  for (final open in [true, false]) {
    final sheet = open ? 'the sheet open' : 'no sheet';

    testWidgets('told by a lobby_update, $sheet', (tester) async {
      final s = await _atTable(tester, sheet: open);
      s.event(
        withValues(ContractSamples.map('ws/lobby/lobby_update'), {
          'data': _named('Anna'),
        }),
      );
      await s.settle(tester);
      _isNow(tester, s, 'Anna');
      expect(find.text('Anna'), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('told by a read, $sheet', (tester) async {
      final s = await _atTable(tester, sheet: open);
      s.serverAt(_named('Anna'));
      unawaited(
        s.container(tester).read(lobbyProvider(s.code).notifier).refreshLobby(),
      );
      await s.settle(tester);
      _isNow(tester, s, 'Anna');
      expect(find.text('Anna'), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('told by the answer, $sheet when it lands', (tester) async {
      final s = await _atTable(tester);
      s.http.answer('POST', _path(s), _named('Anna'));
      final held = s.http.hold(method: 'POST', path: _path(s));
      await _asks(tester, s, 'Anna');
      if (!open) await _closes(tester, s);
      held.releaseAll();
      await s.settle(tester);
      _isNow(tester, s, 'Anna');
      expect(find.text('Anna'), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('an answer to the older name after the newer one\'s is not the '
        'name, $sheet when it lands', (tester) async {
      final s = await _atTable(tester);
      s.http.answer('POST', _path(s), _named('Anna'));
      final held = s.http.hold(method: 'POST', path: _path(s));
      await _asks(tester, s, 'Anna');
      for (var i = 0; i < 40; i++) {
        if (find.text(BannerCopy.tryAgain).evaluate().isNotEmpty) break;
        await s.settle(tester);
      }
      expect(find.text(BannerCopy.tryAgain), findsOneWidget);
      s.http
        ..stopHolding(method: 'POST', path: _path(s))
        ..answer('POST', _path(s), _named('Annie'));
      await _asks(tester, s, 'Annie');
      expect(_sheet, findsNothing);
      if (open) {
        unawaited(
          showRenameSheet(
            tester.element(find.text(TableCopy.start)),
            code: s.code,
          ),
        );
        await s.settle(tester);
      }
      expect(held.length, greaterThan(0));
      held.releaseAll();
      await s.settle(tester);
      _isNow(tester, s, 'Annie');
      await s.close(tester);
    });
  }

  testWidgets('sent and never answered, the sheet closed: the table tells it, '
      'and 01 offers it after a Leave', (tester) async {
    final s = await _atTable(tester);
    s.http.answer('POST', _path(s), 'Server Error', status: 503);
    await _asks(tester, s, 'Anna');
    await _closes(tester, s);
    s
      ..serverAt(_named('Anna'))
      ..event(
        withValues(ContractSamples.map('ws/lobby/lobby_update'), {
          'data': _named('Anna'),
        }),
      );
    await s.settle(tester);
    _isNow(tester, s, 'Anna');
    await _leaves(tester, s);
    expect(find.text('Anna'), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('answers that land after the player left: the newest of them '
      'stands, in whatever order', (tester) async {
    for (final order in [
      [0, 0],
      [1, 0],
    ]) {
      final s = await _atTable(tester);
      final held = s.http.hold(method: 'POST', path: _path(s));
      final lobby = s.container(tester).read(lobbyProvider(s.code).notifier);
      for (final name in ['Anna', 'Annie']) {
        s.http.answer('POST', _path(s), _named(name));
        unawaited(lobby.rename(Door.forTest(), name));
        await tester.pump();
      }
      await _closes(tester, s);
      await _leaves(tester, s);
      _isNow(tester, s, 'Ana');
      for (final next in order) {
        held.release(next);
        await s.settle(tester);
      }
      _isNow(tester, s, 'Annie');
      await s.close(tester);
    }
  });

  test('an answer that lands after the player left gives way to what another '
      'table has said since', () async {
    final phone = ProviderContainer(
      overrides: [
        accountOf(AuthState.authenticated(User(id: 1, displayName: 'Ana'))),
      ],
    );
    addTearDown(phone.dispose);
    final ownName = phone.read(ownNameProvider);
    LobbyState table(String code, String name, int rev) => FromSample.lobby({
      ...serverLobby(code: code, seats: [(id: 1, name: name)]),
      'rev': rev,
    });
    Future<String> after(void Function() heard) async {
      heard();
      await pumpEventQueue();
      final now = phone.read(authProvider) as AuthAuthenticated;
      return now.user.displayName;
    }

    expect(await after(() => ownName.shown(table('AAAAAA', 'Ana', 5))), 'Ana');
    expect(await after(() => ownName.late(table('AAAAAA', 'Anna', 6))), 'Anna');
    expect(await after(() => ownName.late(table('AAAAAA', 'Ana', 5))), 'Anna');
    expect(
      await after(() => ownName.shown(table('BBBBBB', 'Annie', 1))),
      'Annie',
    );
    expect(
      await after(() => ownName.late(table('AAAAAA', 'Anna', 9))),
      'Annie',
    );
  });
}
