import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/web/name_page_stub.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/lobby/presentation/join_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/table_setup.dart';

// A table's link on a phone the game does not know: the web page's own name
// field lies over the app until the app has used the name (#607).

class _Page implements NamePage {
  var typed = Completer<String>();
  var closed = 0;
  var takens = 0;

  /// Asked as the page goes: is the app's own first page still drawn?
  bool Function()? asks;
  bool? overFirstPage;

  @override
  Future<String> get name => typed.future;

  @override
  void taken() {
    takens++;
    typed = Completer<String>();
  }

  @override
  Future<void> close() async {
    closed++;
    overFirstPage = asks?.call();
  }
}

const _code = 'K7QX4M'; // joined.json's
const _join = '/lobbies/$_code/join/';

Future<TableSetup> _open(WidgetTester tester, _Page page) async {
  final setup = await TableSetup.pump(
    tester,
    route: '/join/$_code',
    realAuth: true,
    namePage: page,
  );
  final guest = ContractSamples.map('http/auth/guest_created');
  final ben = memberId(ContractSamples.map('http/lobby/joined'), 'Ben');
  setup.http.answer('POST', '/auth/guest/', {
    ...guest,
    'user': {'id': ben, 'display_name': 'Ben'},
  }, status: 201);
  return setup;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

int _sent(TableSetup setup, String path) => setup.http.requests
    .where((r) => r.method == 'POST' && r.path == path)
    .length;

void main() {
  testWidgets('the app under the page takes no cursor and asks for nothing '
      'until Join is tapped there', (tester) async {
    final page = _Page();
    final setup = await _open(tester, page);
    await _frames(tester);

    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isFalse);
    expect(_sent(setup, '/auth/guest/'), 0);
    expect(page.closed, 0);
    await setup.close(tester);
  });

  testWidgets('its name joins once, and the page goes only when the table is '
      'drawn', (tester) async {
    final page = _Page();
    page.asks = () => find.byType(JoinView).evaluate().isNotEmpty;
    final setup = await _open(tester, page);
    final joined = ContractSamples.map('http/lobby/joined');
    setup.http
      ..answer('POST', _join, joined)
      ..answer('GET', '/lobbies/$_code/', joined);
    final held = setup.http.hold(method: 'POST', path: _join);
    page.typed.complete('Ben');
    await _frames(tester);
    expect(held.length, 1);
    expect(page.closed, 0, reason: 'the answer is not in');

    held.release();
    await _frames(tester);
    expect(find.byType(JoinView), findsNothing);
    expect(page.closed, 1);
    expect(page.overFirstPage, isFalse, reason: 'no fade from 01 is seen');
    expect(_sent(setup, '/auth/guest/'), 1);
    expect(_sent(setup, _join), 1);
    await setup.close(tester);
  });

  for (final (sample, status, banner) in [
    ('join_not_found', 404, BannerCopy.lobbyNotFound),
    ('join_full', 400, BannerCopy.lobbyFull),
    (null, 503, BannerCopy.notSent),
  ]) {
    testWidgets('refused (${sample ?? status}): 01 says so with the name in '
        'its field, and the page is gone', (tester) async {
      final page = _Page();
      final setup = await _open(tester, page);
      setup.http.answer(
        'POST',
        _join,
        sample == null ? 'down' : ContractSamples.map('http/lobby/$sample'),
        status: status,
      );
      page.typed.complete('Ben');
      await _frames(tester);

      expect(said(banner), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Ben',
      );
      expect(page.closed, 1);
      expect(_sent(setup, _join), 1, reason: 'never joined again by itself');
      await setup.close(tester);
    });
  }

  testWidgets('a name somebody at the table has: the page asks again, and the '
      'next one sits down', (tester) async {
    final page = _Page();
    page.asks = () => find.byType(JoinView).evaluate().isNotEmpty;
    final setup = await _open(tester, page);
    final joined = ContractSamples.map('http/lobby/joined');
    setup.http.answer(
      'POST',
      _join,
      ContractSamples.map('http/lobby/join_name_taken'),
      status: 409,
    );
    page.typed.complete('Ana');
    await _frames(tester);
    expect(page.takens, 1);
    expect(page.closed, 0);

    setup.http
      ..answer('POST', _join, joined)
      ..answer('GET', '/lobbies/$_code/', joined);
    page.typed.complete('Ben');
    await _frames(tester);
    expect(page.closed, 1);
    expect(page.overFirstPage, isFalse);
    expect(_sent(setup, _join), 2);
    await setup.close(tester);
  });

  testWidgets('no answer before there is an account: the name stands in 01, '
      'which leaves the keyboard down', (tester) async {
    final page = _Page();
    final setup = await _open(tester, page);
    setup.http.answer('POST', '/auth/guest/', 'down', status: 503);
    page.typed.complete('Ben');
    await _frames(tester);

    expect(page.closed, 1);
    expect(said(BannerCopy.notSent), findsOneWidget);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.controller.text, 'Ben');
    expect(field.focusNode.hasFocus, isFalse);
    await setup.close(tester);
  });

  testWidgets('a sign-in made in another tab meanwhile: the page goes by '
      'itself, at this table or at another', (tester) async {
    for (final elsewhere in [false, true]) {
      final page = _Page();
      final setup = await TableSetup.pump(
        tester,
        route: elsewhere ? '/join/W3XF7K' : '/join/$_code',
        lobby: ContractSamples.map('http/lobby/joined'),
        viewer: 'Ben',
        namePage: page,
      );
      await _frames(tester);
      expect(page.closed, 1, reason: 'elsewhere: $elsewhere');
      page.typed.complete('Ben');
      await _frames(tester);
      expect(_sent(setup, _join), 0);
      expect(page.closed, 1);
      await setup.close(tester);
    }
  });
}
