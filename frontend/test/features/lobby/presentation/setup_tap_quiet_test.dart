import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/chips.dart';
import 'package:midnight_village/design_system/primitives/dots.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

// Speed: a tap on a role on 03 changes that card and the count, twice over:
// when it is shown and when the server answers. The rest of the page is not
// built, measured or painted for it, and a part that does change is never
// left behind.

Finder _card(RoleId role) =>
    find.byWidgetPredicate((w) => w is RoleCard && w.role == role);

/// Where [element] is on 03: the card or the count it is in, or its nearest
/// widgets.
String _placeOf(Element element) {
  String? place(Widget w) => switch (w) {
    RoleCard(:final role) => role.name,
    DeckCount() => 'count',
    _ => null,
  };
  var found = place(element.widget);
  final near = ['${element.widget.runtimeType}'];
  element.visitAncestorElements((a) {
    found ??= place(a.widget);
    if (near.length < 6) near.add('${a.widget.runtimeType}');
    return found == null;
  });
  return found ?? near.join(' < ');
}

/// The words built and the words painted over [act], by where they are.
Future<({Set<String> built, Set<String> painted})> _wordsOver(
  Future<void> Function() act,
) async {
  final built = <String>{};
  final painted = <String>{};
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is Text) built.add(_placeOf(element));
  };
  debugOnProfilePaint = (object) {
    if (object is! RenderParagraph) return;
    if (object.debugCreator case DebugCreator(:final element)) {
      painted.add(_placeOf(element));
    }
  };
  try {
    await act();
  } finally {
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
  }
  return (built: built, painted: painted);
}

void main() {
  /// 03 at Tia's table (for eight with four here and a deck of her own,
  /// unless [sample] says another); the stand-in server keeps what it is sent.
  Future<TableSetup> open(
    WidgetTester tester, {
    String sample = 'detail_seats_8_four_here',
  }) async {
    final lobby = v2Lobby(sample);
    final setup = await TableSetup.pump(tester, lobby: lobby, viewer: 'Tia');
    var rev = lobby['rev'] as int? ?? 0;
    void answer(RequestOptions request) {
      if (request.method == 'PATCH') {
        final given = ((request.data as Map)['settings'] as Map)
            .cast<String, dynamic>();
        final roles = (given['roles'] as Map).cast<String, int>();
        (lobby['settings'] as Map).addAll(given);
        lobby['deck_cards'] = roles;
        lobby['rev'] = ++rev;
        (lobby['deal'] as Map)['have'] = roles.values.fold(0, (a, b) => a + b);
      }
      setup.http.answer(request.method, request.path, lobby);
    }

    for (final method in ['GET', 'PATCH']) {
      setup.http.answerEach(
        method: method,
        path: '/lobbies/D3GL6S/',
        answer: answer,
      );
    }
    await tester.ensureVisible(find.text(TableCopy.editDeck));
    await tester.pump();
    await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
    await setup.settle(tester);
    expect(find.text(DeckCopy.headline), findsOneWidget);
    await tester.ensureVisible(_card(RoleId.hunter));
    await setup.settle(tester);
    return setup;
  }

  int count(WidgetTester tester, RoleId role) =>
      tester.widget<RoleCard>(_card(role)).count;

  int patches(TableSetup setup) =>
      setup.http.requests.where((r) => r.method == 'PATCH').length;

  testWidgets('03: a role put in, and taken out, builds and paints the words '
      'of its card and the count, and no others', (tester) async {
    final setup = await open(tester);
    expect(count(tester, RoleId.hunter), 0);

    final added = await _wordsOver(() async {
      await pressLikeAFinger(tester, _card(RoleId.hunter));
      await setup.settle(tester);
    });
    expect(count(tester, RoleId.hunter), 1);
    expect(patches(setup), 1, reason: 'the server answered too');
    expect(added.built, {'hunter', 'count'});
    expect(added.painted, {'hunter', 'count'});

    final minus = find.descendant(
      of: _card(RoleId.hunter),
      matching: find.byIcon(Icons.remove),
    );
    final removed = await _wordsOver(() async {
      await pressLikeAFinger(tester, minus);
      await setup.settle(tester);
    });
    expect(count(tester, RoleId.hunter), 0);
    expect(patches(setup), 2);
    expect(removed.built, {'hunter', 'count'});
    expect(removed.painted, {'hunter', 'count'});
    await setup.close(tester);
  });

  testWidgets('03: two taps on two roles are both in the deck sent (a card '
      'not built again still reads the deck as it is)', (tester) async {
    final setup = await open(tester);
    await pressLikeAFinger(tester, _card(RoleId.hunter));
    await setup.settle(tester);
    await tester.ensureVisible(_card(RoleId.tanner));
    await pressLikeAFinger(tester, _card(RoleId.tanner));
    await setup.settle(tester);

    final sent = setup.http.requests.lastWhere((r) => r.method == 'PATCH');
    final roles = ((sent.data as Map)['settings'] as Map)['roles'] as Map;
    expect(roles['Hunter'], 1);
    expect(roles['Tanner'], 1);
    await setup.close(tester);
  });

  testWidgets('03: a friend who joins and one who leaves move "N of M" and '
      'the seats taken (the server takes the same range of numbers all the '
      'while, so nothing else on the line changes)', (tester) async {
    final setup = await open(tester, sample: 'detail_seats_8_custom_alone');
    final lobby = setup.lobby!;
    final people =
        v2Lobby('detail_seats_8_four_here')['players'] as List<dynamic>;

    void expectHere(int here) {
      expect(
        find.text(TableCopy.seated.fill({'d': here, 'n': 8})),
        findsOneWidget,
      );
      final seats = tester.widgetList<SeatDot>(find.byType(SeatDot));
      expect(
        [for (final seat in seats) seat.taken],
        [for (var i = 0; i < 8; i++) i < here],
      );
    }

    expectHere(1);
    for (final here in [2, 3, 2]) {
      lobby['players'] = people.take(here).toList();
      setup.event({
        ...ContractSamples.map('ws/lobby/lobby_update_seats_joined'),
        'data': lobby,
      });
      await setup.settle(tester);
      expect(lobby['seats_range'], [3, 10]);
      expectHere(here);
    }
    await setup.close(tester);
  });

  testWidgets('03: at a table set for a number, a card tapped on the Classic '
      'deck makes it the host\'s own: Classic is no longer lit', (
    tester,
  ) async {
    final setup = await open(tester, sample: 'settings_back_to_auto');
    List<String> lit() => [
      for (final chip in tester.widgetList<PresetChip>(find.byType(PresetChip)))
        if (chip.selected) chip.label,
    ];
    expect(lit(), ['Classic']);

    await pressLikeAFinger(tester, _card(RoleId.hunter));
    expect(lit(), isEmpty, reason: 'shown at the tap');
    await setup.settle(tester);
    expect(patches(setup), 1);
    expect(lit(), isEmpty, reason: 'and when the server has answered');
    await setup.close(tester);
  });
}
