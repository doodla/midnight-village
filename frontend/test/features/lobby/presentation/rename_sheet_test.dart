import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/home_gate.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';
import 'package:midnight_village/features/lobby/presentation/name_field.dart';
import 'package:midnight_village/features/lobby/presentation/rename_sheet.dart';

import '../../../../test_screens/table_fixtures.dart' show longNames;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/cursor_handle.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/screen_sweep.dart';
import '../../../helpers/table_setup.dart';

// The sheet a player changes their own name on, over the waiting table: what
// Done, Enter, a tap beside it, a refusal, a lost line and the deal do to it.

const _keyboard = 336.0;

Map<String, dynamic> _named(String name) =>
    v2Lobby('detail_auto_deck_5', rename: {'Ana': name});

String _path(TableSetup s) => '/lobbies/${s.code}/rename/';

/// Ana at her waiting table of five on the smallest phone, the sheet open,
/// the keyboard up.
Future<TableSetup> _open(WidgetTester tester, {String name = 'Ana'}) async {
  tester.view.devicePixelRatio = 1;
  sweepPhone(tester, sweepSizes.first);
  addTearDown(tester.view.reset);
  final s = await TableSetup.pump(
    tester,
    lobby: _named(name),
    viewer: name,
    keyboard: _keyboard,
    realAuth: true,
  );
  unawaited(
    showRenameSheet(tester.element(find.text(TableCopy.start)), code: s.code),
  );
  await s.settle(tester);
  return s;
}

void _takes(TableSetup s, String name) =>
    s.http.answer('POST', _path(s), _named(name));

Future<void> _type(WidgetTester tester, String name) async {
  await tester.enterText(find.byType(EditableText), name);
  await tester.pump();
}

Future<void> _done(WidgetTester tester, TableSetup s) async {
  await pressLikeAFinger(tester, find.text(DeckCopy.done));
  await s.settle(tester);
}

final _sheet = find.byType(SheetScaffold);

final _button = find.descendant(
  of: _sheet,
  matching: find.byType(PrimaryButton),
);

/// The sheet's one button: its word, and whether it is amber.
(String, ButtonPhase) _says(WidgetTester tester) {
  final button = tester.widget<PrimaryButton>(_button);
  return (button.label, button.phase);
}

String _typed(WidgetTester tester) =>
    tester.widget<EditableText>(find.byType(EditableText)).controller.text;

String? _signedInAs(WidgetTester tester, TableSetup s) =>
    switch (s.container(tester).read(authProvider)) {
      AuthAuthenticated(:final user) => user.displayName,
      _ => null,
    };

List<Object?> _asked(TableSetup s) => [
  for (final r in s.http.requests)
    if (r.path == _path(s)) (r.data as Map)['display_name'],
];

/// Enter on what is typed, not waited for.
Future<void> _sends(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.go);
  await tester.pump();
}

/// A tap on the button, the keyboard put away, nudges the field, brings the
/// keyboard back and takes a screen reader to the field.
Future<void> _nudges(WidgetTester tester, TableSetup s) async {
  final field = find.byType(EditableText);
  tester.testTextInput.hide();
  final read = <Object?>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    (message) async {
      if (message case {'type': 'focus', 'nodeId': final id}) read.add(id);
      return null;
    },
  );
  final rest = tester.getTopLeft(field).dx;
  await pressLikeAFinger(tester, _button);
  var nudged = false;
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    nudged |= (tester.getTopLeft(field).dx - rest).abs() > 1;
  }
  await s.settle(tester);
  messenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    null,
  );
  expect(_sheet, findsOneWidget);
  expect(nudged, isTrue, reason: 'the field is nudged');
  expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
  expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard');
  final node = tester.getSemantics(field);
  expect(read, [node.id], reason: 'a screen reader goes to the field');
}

/// With no name in the field "Done" is as ever, and a tap only asks for one.
Future<void> _asksForAName(WidgetTester tester, TableSetup s) async {
  expect(_says(tester), (DeckCopy.done, ButtonPhase.ready));
  await _nudges(tester, s);
  expect(
    tester.getSemantics(find.byType(EditableText)).label,
    contains(JoinCopy.nameHint),
  );
}

void main() {
  testWidgets(
    'it opens on the name the player has, the keyboard up and the '
    'cursor at its end, with Done and nothing else',
    (tester) async {
      final s = await _open(tester);

      expect(_typed(tester), 'Ana');
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(tester.testTextInput.isVisible, isTrue);
      expect(handleUnderCursor(tester), isNull);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .controller
            .selection,
        const TextSelection.collapsed(offset: 3),
      );
      expect(
        tester
            .widgetList<Text>(
              find.descendant(of: _sheet, matching: find.byType(Text)),
            )
            .map((t) => t.data)
            .where((t) => t != JoinCopy.nameHint),
        [DeckCopy.done],
      );
      await s.close(tester);
      // The web selects the whole name on focus, as a desktop does; a phone's
      // app does not.
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  for (final (how, send) in <(String, Future<void> Function(WidgetTester))>[
    ('Done', (t) => pressLikeAFinger(t, find.text(DeckCopy.done))),
    ('Enter', (t) => t.testTextInput.receiveAction(TextInputAction.go)),
  ]) {
    testWidgets('$how: the table and this phone have the new name, and '
        'nothing of the table starts again', (tester) async {
      final s = await _open(tester);
      _takes(s, 'Anna');
      final shell = tester.element(find.byType(TableShell));
      final table = tester.element(find.byType(AtTableScreen));
      final sockets = s.lobbyConnections.length;
      final before = s.count('GET', '/lobbies/${s.code}/');

      await _type(tester, 'Anna');
      await send(tester);
      await s.settle(tester);

      expect(_sheet, findsNothing);
      expect(_asked(s), ['Anna']);
      expect(find.text('Anna'), findsOneWidget);
      expect(find.text('Ana'), findsNothing);
      expect(_signedInAs(tester, s), 'Anna');
      expect(s.saved['display_name'], 'Anna');
      expect(s.saved['user_id'], '${s.viewerId}');
      expect(s.saved['access_token'], 'saved-access');
      expect(s.saved['refresh_token'], 'saved-refresh');
      expect(tester.element(find.byType(TableShell)), same(shell));
      expect(tester.element(find.byType(AtTableScreen)), same(table));
      expect(s.lobbyConnections, hasLength(sockets));
      expect(s.count('GET', '/lobbies/${s.code}/'), before);
      await s.close(tester);
    });
  }

  testWidgets('back at 01 the renamed player has the new name in the field', (
    tester,
  ) async {
    final s = await _open(tester);
    _takes(s, 'Anna');
    await _type(tester, 'Anna');
    await _done(tester, s);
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
    expect(_typed(tester), 'Anna');
    await s.close(tester);
  });

  testWidgets('a new name that lands at 01 leaves the screen and what '
      'is typed there', (tester) async {
    final s = await TableSetup.pump(tester, signedInAs: 'Ana', realAuth: true);
    final screen = tester.element(find.byType(JoinScreen));
    await tester.enterText(find.byType(EditableText).first, 'Annie');
    await s.settle(tester);
    final gate = tester.element(find.byType(HomeGate));

    await s.container(tester).read(authProvider.notifier).renamed(900, 'Anna');
    await tester.pump();

    expect(_signedInAs(tester, s), 'Anna');
    expect(find.byType(OpeningWait), findsNothing);
    expect(tester.element(find.byType(JoinScreen)), same(screen));
    expect(tester.element(find.byType(HomeGate)), same(gate));
    expect(find.text('Annie'), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the name of a friend at the table is taken like any other', (
    tester,
  ) async {
    final s = await _open(tester);
    _takes(s, 'Ben');
    await _type(tester, 'Ben');
    await _done(tester, s);
    expect(_sheet, findsNothing);
    expect(find.text('Ben'), findsNWidgets(2));
    await s.close(tester);
  });

  testWidgets('the same name, or a tap beside the sheet, closes it and asks '
      'nothing', (tester) async {
    final s = await _open(tester);
    await _type(tester, 'Ana ');
    await _done(tester, s);
    expect(_sheet, findsNothing);

    unawaited(
      showRenameSheet(tester.element(find.text(TableCopy.start)), code: s.code),
    );
    await s.settle(tester);
    await _type(tester, 'Anna');
    await pressAtLikeAFinger(tester, const Offset(180, 20));
    await s.settle(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(_asked(s), isEmpty);
    expect(_signedInAs(tester, s), 'Ana');
    await s.close(tester);
  });

  for (final (what, typed) in [('no name', ''), ('only spaces', '   ')]) {
    testWidgets('$what: Done is as ever, and a tap on it sends nothing, nudges '
        'the field, brings the keyboard back and has it read out', (
      tester,
    ) async {
      final s = await _open(tester);
      await _type(tester, typed);
      await _asksForAName(tester, s);
      expect(_asked(s), isEmpty);
      await s.close(tester);
    });
  }

  testWidgets('no answer: the name stays in the field, the one button says '
      '"Try again", and it lands by itself once the line is back', (
    tester,
  ) async {
    final s = await _open(tester);
    s.http.answer('POST', _path(s), 'Server Error', status: 503);
    await _type(tester, 'Anna');
    await _done(tester, s);
    expect(_typed(tester), 'Anna');
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(_says(tester), (BannerCopy.tryAgain, ButtonPhase.ready));
    expect(find.text(DeckCopy.done), findsNothing);
    expect(_signedInAs(tester, s), 'Ana');

    _takes(s, 'Anna');
    s.networkBack();
    await s.settle(tester);
    expect(_sheet, findsNothing);
    expect(find.text('Anna'), findsOneWidget);
    expect(_signedInAs(tester, s), 'Anna');
    await s.close(tester);
  });

  testWidgets('no answer, then a tap on "Try again": the same name goes again '
      'and lands', (tester) async {
    final s = await _open(tester);
    s.http.answer('POST', _path(s), 'Server Error', status: 503);
    await _type(tester, 'Anna');
    await _done(tester, s);
    _takes(s, 'Anna');
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await s.settle(tester);
    expect(_sheet, findsNothing);
    expect(_asked(s).toSet(), {'Anna'});
    expect(_signedInAs(tester, s), 'Anna');
    await s.close(tester);
  });

  testWidgets('no answer, then typed on: "Done" is back and asks for what is '
      'typed now; the lost name typed again is "Try again"', (tester) async {
    final s = await _open(tester);
    s.http.answer('POST', _path(s), 'Server Error', status: 503);
    await _type(tester, 'Anna');
    await _done(tester, s);
    await _type(tester, 'Anne');
    expect(_says(tester), (DeckCopy.done, ButtonPhase.ready));
    expect(said(BannerCopy.notSent), findsNothing);
    await _type(tester, '');
    final asked = _asked(s).length;
    await _asksForAName(tester, s);
    expect(_asked(s), hasLength(asked));
    await _type(tester, 'Anna');
    expect(_says(tester), (BannerCopy.tryAgain, ButtonPhase.ready));

    await _type(tester, 'Anne');
    _takes(s, 'Anne');
    await _done(tester, s);
    expect(_sheet, findsNothing);
    expect(_asked(s).last, 'Anne');
    expect(_signedInAs(tester, s), 'Anne');
    await s.close(tester);
  });

  testWidgets('emptied while a name is on its way: Done asks for one, and the '
      'name that lands leaves the sheet open', (tester) async {
    final s = await _open(tester);
    _takes(s, 'Anna');
    final held = s.http.hold(method: 'POST', path: _path(s));
    await _type(tester, 'Anna');
    await _sends(tester);
    await _type(tester, '');
    await _asksForAName(tester, s);
    expect(held.length, 1);
    held.release();
    await s.settle(tester);
    expect(_sheet, findsOneWidget);
    expect(_asked(s), ['Anna']);
    expect(_signedInAs(tester, s), 'Anna');
    await s.close(tester);
  });

  testWidgets('while it is on its way Done is busy and one is sent; closed '
      'meanwhile, the name that lands is still the player\'s', (tester) async {
    final s = await _open(tester);
    _takes(s, 'Anna');
    final held = s.http.hold(method: 'POST', path: _path(s));
    await _type(tester, 'Anna');
    await _sends(tester);
    await _sends(tester);
    expect(held.length, 1);
    expect(tester.widget<PrimaryButton>(_button).busy, isTrue);
    await pressAtLikeAFinger(tester, const Offset(180, 20));
    await s.settle(tester);
    expect(_sheet, findsNothing);
    held.release();
    await s.settle(tester);
    expect(find.text('Anna'), findsOneWidget);
    expect(_signedInAs(tester, s), 'Anna');
    await s.close(tester);
  });

  for (final (what, sample, status) in [
    ('playing at another table', 'http/lobby/rename_in_another_game', 409),
    ('the table is dealt', 'http/lobby/rename_in_game', 409),
    ('not at this table', 'http/lobby/rename_not_member', 403),
    ('no such table', 'http/lobby/not_found', 404),
  ]) {
    testWidgets('refused ($what): the sheet closes with no words, the table '
        'is read again, the name is as it was', (tester) async {
      final s = await _open(tester);
      s.http.answer(
        'POST',
        _path(s),
        ContractSamples.map(sample),
        status: status,
        offContract: status == 404,
      );
      final reads = s.count('GET', '/lobbies/${s.code}/');
      await _type(tester, 'Anna');
      await _done(tester, s);
      expect(_sheet, findsNothing);
      expect(said(BannerCopy.notSent), findsNothing);
      expect(s.count('GET', '/lobbies/${s.code}/'), greaterThan(reads));
      expect(_asked(s), hasLength(1));
      expect(_signedInAs(tester, s), 'Ana');
      expect(s.saved['display_name'], 'Ana');
      await s.close(tester);
    });
  }

  testWidgets('a name the server does not take: the sheet stays with it and '
      'nudges the field, each time', (tester) async {
    final s = await _open(tester);
    s.http.answer(
      'POST',
      _path(s),
      ContractSamples.map('http/lobby/rename_no_name'),
      status: 400,
    );
    await _type(tester, 'Anna');
    for (var time = 1; time <= 2; time++) {
      await _nudges(tester, s);
      expect(_asked(s), hasLength(time));
      expect(_typed(tester), 'Anna');
      expect(_says(tester), (DeckCopy.done, ButtonPhase.ready));
    }
    expect(_signedInAs(tester, s), 'Ana');
    _takes(s, 'Anne');
    await _type(tester, 'Anne');
    await _done(tester, s);
    expect(_sheet, findsNothing);
    expect(_signedInAs(tester, s), 'Anne');
    await s.close(tester);
  });

  testWidgets('a name a friend here has: "Taken here" stands under it until it '
      'is changed, and another one lands', (tester) async {
    final s = await _open(tester);
    s.http.answer(
      'POST',
      _path(s),
      ContractSamples.map('http/lobby/join_name_taken'),
      status: 409,
    );
    await _type(tester, 'Ben');
    await _done(tester, s);
    expect(_sheet, findsOneWidget);
    expect(find.text(BannerCopy.nameTaken), findsOneWidget);
    expect(_says(tester), (DeckCopy.done, ButtonPhase.ready));
    expect(_signedInAs(tester, s), 'Ana');
    final sent = s.http.requests.lastWhere((r) => r.path == _path(s));
    expect((sent.data! as Map)['names_apart'], isTrue);
    _takes(s, 'Ben K');
    await _type(tester, 'Ben K');
    expect(find.text(BannerCopy.nameTaken), findsNothing);
    await _done(tester, s);
    expect(_sheet, findsNothing);
    expect(_signedInAs(tester, s), 'Ben K');
    await s.close(tester);
  });

  for (final (how, send) in <(String, Future<void> Function(WidgetTester))>[
    ('Done', (t) => pressLikeAFinger(t, find.text(DeckCopy.done))),
    ('Enter', (t) => t.testTextInput.receiveAction(TextInputAction.go)),
  ]) {
    testWidgets('$how with another name while one is on its way: the newer '
        'one goes as soon as that has ended', (tester) async {
      final s = await _open(tester);
      final held = s.http.hold(method: 'POST', path: _path(s));
      _takes(s, 'Anna');
      await _type(tester, 'Anna');
      await _sends(tester);
      _takes(s, 'Annie');
      await _type(tester, 'Annie');
      expect(tester.widget<PrimaryButton>(_button).busy, isFalse);
      await send(tester);
      await tester.pump();
      expect(tester.widget<PrimaryButton>(_button).busy, isTrue);
      expect(_asked(s), ['Anna']);
      held.release();
      await s.settle(tester);
      expect(_asked(s), ['Anna', 'Annie']);
      expect(_sheet, findsOneWidget);
      held.release();
      await s.settle(tester);
      expect(_sheet, findsNothing);
      expect(find.text('Annie'), findsOneWidget);
      expect(_signedInAs(tester, s), 'Annie');
      expect(s.saved['display_name'], 'Annie');
      await s.close(tester);
    });
  }

  testWidgets('the name they had, asked for while another is on its way, is '
      'theirs again', (tester) async {
    final s = await _open(tester);
    final held = s.http.hold(method: 'POST', path: _path(s));
    _takes(s, 'Anna');
    await _type(tester, 'Anna');
    await _sends(tester);
    _takes(s, 'Ana');
    await _type(tester, 'Ana');
    await _sends(tester);
    expect(_sheet, findsOneWidget);
    held.release();
    await s.settle(tester);
    held.release();
    await s.settle(tester);
    expect(_sheet, findsNothing);
    expect(_asked(s), ['Anna', 'Ana']);
    expect(_signedInAs(tester, s), 'Ana');
    await s.close(tester);
  });

  testWidgets('Back closes the sheet and nothing else, and asks nothing', (
    tester,
  ) async {
    final s = await _open(tester);
    await _type(tester, 'Anna');
    await tester.binding.handlePopRoute();
    await s.settle(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(_asked(s), isEmpty);
    expect(_signedInAs(tester, s), 'Ana');
    await s.close(tester);
  });

  testWidgets('taken off the table while it is open: 01, with no sheet over '
      'it', (tester) async {
    final s = await _open(tester);
    await _type(tester, 'Anna');
    s.http
      ..answer(
        'GET',
        '/me/table/',
        ContractSamples.map('http/lobby/my_table_none'),
      )
      ..answer(
        'GET',
        '/lobbies/${s.code}/',
        ContractSamples.map('http/lobby/not_found'),
        status: 404,
        offContract: true,
      );
    s.lobbySocketDown(tester, s.code);
    for (var i = 0; i < 5; i++) {
      await s.settle(tester);
    }
    expect(_sheet, findsNothing);
    expect(find.byType(JoinScreen), findsOneWidget);
    expect(_asked(s), isEmpty);
    await s.close(tester);
  });

  testWidgets('an older server without the route: the sheet closes, the table '
      'stays', (tester) async {
    final s = await _open(tester);
    s.http.answer(
      'POST',
      _path(s),
      '<h1>Not Found</h1>',
      status: 404,
      offContract: true,
    );
    await _type(tester, 'Anna');
    await _done(tester, s);
    expect(_sheet, findsNothing);
    expect(find.byType(AtTableScreen), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the cards are dealt while it is open: it closes and the night '
      'begins', (tester) async {
    final s = await _open(tester);
    await _type(tester, 'Anna');
    s.http
      ..answer(
        'GET',
        '/lobbies/${s.code}/',
        withValues(_named('Ana'), {'status': 'in_game'}),
      )
      ..answer(
        'GET',
        '/me/table/',
        serverMyTable(
          code: s.code,
          status: 'in_game',
          gameId: recordedMe('me_look_stage')['game_id'] as String,
        ),
      );
    s
      ..answerGame(recordedMe('me_look_stage'))
      ..event(
        withValues(ContractSamples.map('ws/lobby/game_started'), {
          'game_id': recordedMe('me_look_stage')['game_id'],
        }),
      );
    await s.settle(tester);
    await s.settle(tester);
    expect(_sheet, findsNothing);
    expect(find.byType(AtTableScreen), findsNothing);
    expect(said(BannerCopy.notSent), findsNothing);
    expect(_asked(s), isEmpty);
    await s.close(tester);
  });

  testWidgets('the keyboard covers neither the field nor the button, and the '
      'two never touch, on any phone at any text size, the longest name in it '
      'and not sent', (tester) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final s = await _open(tester, name: longNames['Cleo']!);
    s.http.answer('POST', _path(s), 'Server Error', status: 503);

    void clear(Finder what, String at) {
      final height = tester.view.physicalSize.height;
      final box = tester.getRect(what);
      expect(box.bottom, lessThanOrEqualTo(height - _keyboard), reason: at);
      expect(box.top, greaterThanOrEqualTo(0), reason: at);
    }

    Future<void> everywhere(List<Finder> seen) async {
      for (final scale in sweepScales) {
        for (final size in sweepSizes) {
          sweepPhone(tester, size);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          for (final what in seen) {
            clear(what, '$what at ${sizeLabel(size)} text x$scale');
          }
          expect(
            tester.getRect(_button).top -
                tester.getRect(find.byType(NameField)).bottom,
            greaterThanOrEqualTo(Space.lgPlus),
            reason: '${sizeLabel(size)} text x$scale',
          );
        }
      }
      sweepPhone(tester, sweepSizes.last);
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      await tester.pump();
    }

    await everywhere([find.byType(NameField), _button]);
    await _type(tester, 'Rosalind Fairweathe');
    await _done(tester, s);
    expect(said(BannerCopy.notSent), findsOneWidget);
    expect(_says(tester).$1, BannerCopy.tryAgain);
    await everywhere([find.byType(NameField), _button]);
    s.http.answer(
      'POST',
      _path(s),
      ContractSamples.map('http/lobby/join_name_taken'),
      status: 409,
    );
    await pressLikeAFinger(tester, _button);
    await s.settle(tester);
    final taken = find.text(BannerCopy.nameTaken);
    expect(taken, findsOneWidget);
    await everywhere([find.byType(NameField), taken, _button]);
    await s.close(tester);
  });
}
