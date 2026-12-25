import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/art_decoded.dart';
import '../test/helpers/contract/contract_samples.dart';
import '../test/helpers/contract/server_json.dart';
import '../test/helpers/mock_http_client.dart';
import '../test/helpers/shell_setup.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;

const _dir = String.fromEnvironment('OUT');
const _step = Duration(microseconds: 16667);

class _Film {
  _Film(this.name) {
    Directory('$_dir/$name').createSync(recursive: true);
  }
  final String name;
  var n = 0;
  Future<void> frame(WidgetTester tester) async {
    final png = await tester.runAsync(() async {
      final image = await captureImage(tester.binding.rootElement!);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    File('$_dir/$name/${(n++).toString().padLeft(3, '0')}.png').writeAsBytesSync(png!);
  }

  Future<void> run(WidgetTester tester, int frames) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(_step);
      await frame(tester);
    }
  }

  Future<void> tap(WidgetTester tester, Offset at) async {
    final f = await tester.startGesture(at);
    await run(tester, 5);
    await f.up();
  }
}

void main() {
  Future<(ShellSetup, _Film)> open(WidgetTester tester, String name, Map<String, dynamic> me,
      {Size size = const Size(411, 823), double text = 1}) async {
    const r = 2.0;
    tester.view.physicalSize = size * r;
    tester.view.devicePixelRatio = r;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(tester.view.reset);
    debugDisableShadows = false;
    final s = await ShellSetup.pump(tester, me, learned: Cue.values.toSet());
    await s.settle(tester);
    await loadPictures(tester);
    await tester.pump(const Duration(seconds: 1));
    final film = _Film(name);
    await film.run(tester, 12);
    return (s, film);
  }

  Offset plaque(WidgetTester t) => t.getCenter(find.byType(PrimaryButton).last);
  Offset slip(WidgetTester t, String name) => t.getCenter(find.widgetWithText(VoteSlip, name));
  void answer(ShellSetup s, String sample, int? target) => s.http.answer('POST', '/onuw/games/${s.gameId}/vote/',
      withValues(ContractSamples.map('http/game/$sample'), {'target_player_id': target}));
  Future<void> end(WidgetTester t, ShellSetup s) async {
    debugDisableShadows = true;
    await s.settle(t);
    await s.close(t);
  }

  for (final (name, wait) in [('quick', 3), ('slow', 48)]) {
    testWidgets(name, (tester) async {
      final (s, film) = await open(tester, name, recordedMe('me_voting_picked'));
      final held = s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/vote/');
      answer(s, 'vote_locked', 29);
      await film.tap(tester, plaque(tester));
      await film.run(tester, wait);
      held.releaseAll();
      await film.run(tester, 40);
      await end(tester, s);
    });
  }

  testWidgets('lost', (tester) async {
    final (s, film) = await open(tester, 'lost', recordedMe('me_voting_picked'));
    final held = s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/vote/');
    s.failPost('/vote/');
    await film.tap(tester, plaque(tester));
    await film.run(tester, 40);
    held.releaseAll();
    s.http.stopHolding(method: 'POST', path: '/onuw/games/${s.gameId}/vote/');
    for (var i = 0; i < 400 && find.text(BannerCopy.tryAgain).evaluate().isEmpty; i++) {
      await tester.pump(_step);
    }
    await film.run(tester, 45);
    await end(tester, s);
  });

  testWidgets('change', (tester) async {
    final (s, film) = await open(tester, 'change', recordedMe('me_voting_locked'));
    await film.tap(tester, slip(tester, 'Ben'));
    await film.run(tester, 30);
    final held = s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/vote/');
    answer(s, 'vote_locked', 28);
    await film.tap(tester, plaque(tester));
    await film.run(tester, 24);
    held.releaseAll();
    await film.run(tester, 40);
    await end(tester, s);
  });

  testWidgets('noone', (tester) async {
    final (s, film) = await open(tester, 'noone', recordedMe('me_voting_unpicked'));
    answer(s, 'vote_repicked', null);
    await film.tap(tester, slip(tester, VoteCopy.noOne));
    await film.run(tester, 30);
    final held = s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/vote/');
    answer(s, 'vote_locked', null);
    await film.tap(tester, plaque(tester));
    await film.run(tester, 18);
    held.releaseAll();
    await film.run(tester, 40);
    await end(tester, s);
  });

  for (final (name, size, text) in [('ten', const Size(411, 823), 1.0), ('ten_small', const Size(360, 640), 1.0), ('big_text', const Size(360, 640), 1.3)]) {
    testWidgets(name, (tester) async {
      final me = name == 'big_text' ? recordedMe('me_voting_picked') : sheet.tableOf(sheet.recordedMe('me_voting_picked'), add: 5, rename: const {'Cleo': 'Cleo', 'Seat 32': 'Rosalind Fairweather-Okonkwo'});
      final (s, film) = await open(tester, name, me, size: size, text: text);
      final held = s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}/vote/');
      answer(s, 'vote_locked', 29);
      await film.tap(tester, plaque(tester));
      await film.run(tester, 3);
      held.releaseAll();
      await film.run(tester, 40);
      await end(tester, s);
    });
  }
}
