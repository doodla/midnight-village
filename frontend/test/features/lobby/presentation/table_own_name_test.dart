import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/tilted_paper.dart';
import 'package:midnight_village/features/lobby/presentation/name_field.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/live_game_setup.dart' show recordedMe;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/reach.dart';
import '../../../helpers/screen_sweep.dart';
import '../../../helpers/table_setup.dart';

// A tap on the player's own name at the waiting table opens the sheet they
// change it on: whose name, how near, what a screen reader hears, and when not.

const _long = 'Christopherina Woods';

/// Ana's table of ten: the recorded nine and one more, Ana and Ben renamed.
Map<String, dynamic> _ten() {
  final lobby = v2Lobby(
    'detail_auto_deck_9',
    rename: {'Ana': _long, 'Ben': 'Bartholomew Longname'},
  );
  final players = lobby['players'] as List;
  final tenth = jsonDecode(jsonEncode(players.last)) as Map<String, dynamic>;
  (tenth['user'] as Map)
    ..['id'] = 9999
    ..['display_name'] = 'Philippa Ravenscroft';
  players.add(tenth);
  return lobby;
}

Future<TableSetup> _at(
  WidgetTester tester,
  Map<String, dynamic> lobby,
  String viewer, {
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  sweepPhone(tester, sweepSizes.first);
  addTearDown(tester.view.reset);
  return TableSetup.pump(
    tester,
    lobby: lobby,
    viewer: viewer,
    textScale: textScale,
    realAuth: true,
  );
}

Finder _row(String name) =>
    find.byWidgetPredicate((w) => w is PlayerRow && w.name == name);

final _sheet = find.byType(NameField);

/// The paper of [name]'s row, without the room round it.
Rect _paper(WidgetTester tester, String name) => tester.getRect(
  find.descendant(of: _row(name), matching: find.byType(TiltedPaper)).first,
);

Future<void> _pressAt(WidgetTester tester, TableSetup s, Offset at) async {
  await pressAtLikeAFinger(tester, at);
  await s.settle(tester);
}

void main() {
  for (final (who, viewer) in [('host', 'Ana'), ('guest', 'Ben')]) {
    testWidgets("the $who's own name opens the sheet with that name", (
      tester,
    ) async {
      final s = await _at(tester, v2Lobby('detail_auto_deck_5'), viewer);
      await tester.ensureVisible(_row(viewer));
      await s.settle(tester);
      await _pressAt(tester, s, tester.getCenter(find.text(viewer)));
      expect(_sheet, findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        viewer,
      );
    });

    testWidgets("somebody else's name does nothing for the $who", (
      tester,
    ) async {
      final s = await _at(tester, v2Lobby('detail_auto_deck_5'), viewer);
      for (final other in ['Ana', 'Ben', 'Cleo', 'Dev', 'Esme']) {
        if (other == viewer) continue;
        await tester.ensureVisible(_row(other));
        await s.settle(tester);
        await _pressAt(tester, s, tester.getCenter(_row(other)));
        expect(_sheet, findsNothing, reason: other);
        expect(tester.widget<PlayerRow>(_row(other)).onTap, isNull);
      }
    });
  }

  for (final (viewer, scale) in [('Ana', 1.0), ('Ben', 1.6)]) {
    testWidgets('five, $viewer, text x$scale: 48 to touch, in the gaps only', (
      tester,
    ) async {
      await _at(
        tester,
        v2Lobby('detail_auto_deck_5'),
        viewer,
        textScale: scale,
      );
      _reaches(tester, viewer);
    });
  }

  for (final viewer in [_long, 'Bartholomew Longname']) {
    testWidgets('ten friends, $viewer, 360 x 640, text x1.6', (tester) async {
      final s = await _at(tester, _ten(), viewer, textScale: 1.6);
      await tester.ensureVisible(_row(viewer));
      await s.settle(tester);
      _reaches(tester, viewer);
      await _pressAt(tester, s, tester.getCenter(find.text(viewer)));
      expect(_sheet, findsOneWidget);
    });
  }

  testWidgets('a screen reader: a button "Change your name", the name read', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final s = await _at(tester, v2Lobby('detail_auto_deck_5'), 'Ben');
    final node = find.semantics.byLabel(
      RegExp('^${SpokenCopy.changeName}\n(.*\n)*Ben(\n|\$)'),
    );
    final data = node.evaluate().single.getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isSelected.toBoolOrNull(), isNull);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    tester.semantics.tap(node);
    await s.settle(tester);
    expect(_sheet, findsOneWidget);
    semantics.dispose();
  });

  testWidgets('no tap while the game is starting, nothing moved', (
    tester,
  ) async {
    final s = await _at(tester, v2Lobby('detail_auto_deck_5'), 'Ana');
    final before = _paper(tester, 'Ana');
    final start = '/onuw/lobbies/${s.code}/start/';
    s.http.answer(
      'POST',
      start,
      ContractSamples.map('http/game/started_with_look'),
      status: 201,
    );
    s.answerGame(recordedMe('me_look_stage'));
    final answer = s.http.hold(method: 'POST', path: start);
    await pressLikeAFinger(tester, find.text(TableCopy.start));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.widget<PlayerRow>(_row('Ana')).onTap, isNull);
    expect(_paper(tester, 'Ana'), before);
    await pressAtLikeAFinger(tester, before.center);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_sheet, findsNothing);
    s.http.stopHolding(method: 'POST', path: start);
    answer.releaseAll();
    await s.settle(tester);
  });

  testWidgets('a new name keeps its paper: the same tilt, the same edge', (
    tester,
  ) async {
    final s = await _at(tester, v2Lobby('detail_auto_deck_5'), 'Ana');
    TiltedPaper paper(String name) => tester.widget<TiltedPaper>(
      find.descendant(of: _row(name), matching: find.byType(TiltedPaper)),
    );
    final before = paper('Ben');
    final place = _paper(tester, 'Ben');
    s.event(
      withValues(ContractSamples.map('ws/lobby/lobby_update'), {
        'data': v2Lobby('detail_auto_deck_5', rename: {'Ben': 'Bo'}),
      }),
    );
    await s.settle(tester);
    expect(paper('Bo').angle, before.angle);
    expect(paper('Bo').decoration, before.decoration);
    expect(_paper(tester, 'Bo'), place);
  });
}

/// [name]'s row takes a finger 48 by 48 at least, and none of its neighbours'
/// paper.
void _reaches(WidgetTester tester, String name) {
  final row = tester.getRect(_row(name));
  expect(row.height, greaterThanOrEqualTo(fingerSide));
  expect(row.width, greaterThanOrEqualTo(fingerSide));
  for (final other in tester.widgetList<PlayerRow>(find.byType(PlayerRow))) {
    if (other.name == name) continue;
    expect(
      row.overlaps(tester.getRect(_row(other.name))),
      isFalse,
      reason: '${other.name} is not touched',
    );
  }
}
