import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_foot.dart';
import 'package:midnight_village/design_system/board/lobby_cards_paper.dart';
import 'package:midnight_village/design_system/board/lobby_code_paper.dart';
import 'package:midnight_village/design_system/board/lobby_friend.dart';
import 'package:midnight_village/design_system/board/lobby_names.dart';
import 'package:midnight_village/design_system/board/lobby_paper.dart';
import 'package:midnight_village/design_system/board/lobby_places.dart';
import 'package:midnight_village/design_system/board/lobby_windows.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';

import '../../helpers/finger.dart';
import '../../helpers/table_setup.dart';
import 'lobby_harness.dart';

const _sizes = [
  Size(411, 915),
  Size(390, 844),
  Size(360, 740),
  Size(360, 640),
  Size(360, 560),
];

LobbyFriend _friend(int id, [TokenId? token]) =>
    LobbyFriend(id: id, name: 'N$id', token: token);

Map<String, Rect> _signs(WidgetTester tester) => {
  for (final element in find.byType(LobbySign).evaluate())
    (element.widget as LobbySign).friend.name: tester.getRect(
      find.byWidget(element.widget),
    ),
};

/// [body] without the last [n] who sat down.
Map<String, dynamic> _fewer(Map<String, dynamic> body, int n) {
  final players = body['players'] as List;
  return {...body, 'players': players.sublist(0, players.length - n)};
}

void main() {
  test('ten names have their place on every phone, over the foot, and the '
      'code stays large enough to scan', () {
    for (final size in _sizes) {
      for (final twoLines in [false, true]) {
        final places = LobbyPlaces(size: size, foot: 72, twoLines: twoLines);
        final reason = '$size, two lines: $twoLines';
        expect(places.overflow, lessThan(1), reason: reason);
        expect(places.codeSide, greaterThanOrEqualTo(112), reason: reason);
        expect(places.cards.width, greaterThan(100), reason: reason);
        expect(places.nameSize, greaterThanOrEqualTo(14), reason: reason);
        for (final (i, a) in places.names.indexed) {
          expect(a.top, greaterThanOrEqualTo(places.code.bottom));
          for (final b in places.names.skip(i + 1)) {
            expect(a.deflate(0.1).overlaps(b.deflate(0.1)), isFalse);
          }
        }
      }
    }
  });

  test('a friend keeps their place when others come and go', () {
    final seats = LobbySeats(1);
    expect(seats.follow([_friend(2), _friend(1), _friend(3)]), {
      1: 0,
      2: 1,
      3: 2,
    });
    expect(seats.follow([_friend(1), _friend(3)]), {1: 0, 3: 2});
    expect(seats.follow([_friend(1), _friend(3), _friend(4)]), {
      1: 0,
      3: 2,
      4: 1,
    });
  });

  test('a sign has one house, whoever else is here', () {
    final alone = LobbyWindows.homes([_friend(1, TokenId.hare)]);
    final many = LobbyWindows.homes([
      _friend(3, TokenId.teapot),
      _friend(2, TokenId.crow),
      _friend(1, TokenId.hare),
      _friend(4),
    ]);
    int home(List<LobbyFriend?> homes, int id) =>
        homes.indexWhere((friend) => friend?.id == id);
    expect(home(many, 1), home(alone, 1));
    expect(many.nonNulls, hasLength(4));
  });

  testWidgets('a newcomer moves nobody and nothing', (tester) async {
    final full = v2Lobby('detail_auto_deck_9');
    final table = LobbyHarness(_fewer(full, 4));
    await table.pump(tester);
    final before = _signs(tester);
    final code = tester.getRect(find.byType(LobbyCodePaper));
    final foot = tester.getRect(find.byType(BoldFoot));
    expect(before, hasLength(5));

    table.body = full;
    await tester.pumpWidget(table.build());
    await tester.pump(const Duration(seconds: 1));
    final after = _signs(tester);
    expect(after, hasLength(9));
    for (final MapEntry(key: name, value: at) in before.entries) {
      expect(after[name], at, reason: name);
    }
    expect(tester.getRect(find.byType(LobbyCodePaper)), code);
    expect(tester.getRect(find.byType(BoldFoot)), foot);
  });

  testWidgets('every name is written whole on every phone, at large text too', (
    tester,
  ) async {
    for (final (state, table) in lobbyStates) {
      for (final size in _sizes) {
        final harness = table();
        await harness.pump(tester, size: size);
        for (final player in harness.lobby.players) {
          final sign = find.byWidgetPredicate(
            (w) => w is LobbySign && w.friend.id == player.id,
          );
          final name = tester
              .widgetList<Text>(
                find.descendant(of: sign, matching: find.byType(Text)),
              )
              .first;
          expect(name.data!.replaceAll('\u200B', ''), player.displayName);
          expect(name.style!.fontSize, greaterThanOrEqualTo(14));
          final box = tester.renderObject<RenderBox>(
            find.descendant(of: sign, matching: find.byWidget(name)),
          );
          expect(box.size.width, greaterThan(0), reason: '$state $size');
        }
        expect(tester.takeException(), isNull, reason: '$state $size');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the foot is as tall whatever its button says', (tester) async {
    for (final size in _sizes) {
      final body = v2Lobby('detail_seats_8_four_here');
      final heights = <double>{};
      for (final fewer in [2, 0]) {
        await LobbyHarness(_fewer(body, fewer)).pump(tester, size: size);
        heights.add(tester.getSize(find.byType(BoldFoot)).height);
        await tester.pumpWidget(const SizedBox());
      }
      expect(heights, hasLength(1), reason: '$size');
    }
  });

  testWidgets('the papers are the ways in: the code shares, the cards open '
      'the set-up', (tester) async {
    final table = LobbyHarness(v2Lobby('detail_deck_simple_4'));
    await table.pump(tester);
    await pressLikeAFinger(tester, find.byType(LobbyCodePaper));
    await pressLikeAFinger(tester, find.byType(LobbyCardsPaper));
    await pressLikeAFinger(tester, find.text(TableCopy.start).hitTestable());
    expect(table.taps, ['share', 'deck', 'start']);

    // The host's leaving hands the table on: it asks first.
    await pressLikeAFinger(tester, find.text(CommonCopy.leave).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text(TableCopy.stay), findsOneWidget);
    expect(table.taps, hasLength(3));
  });

  testWidgets('a guest reads who starts, and leaves with one tap', (
    tester,
  ) async {
    final table = LobbyHarness(v2Lobby('detail_auto_deck_5'), guest: true);
    await table.pump(tester);
    expect(find.text(TableCopy.hostDeals.fill({'host': 'Ana'})), findsOne);
    await pressLikeAFinger(tester, find.byType(LobbyCardsPaper));
    await pressLikeAFinger(tester, find.text(CommonCopy.leave).hitTestable());
    expect(table.taps, ['leave']);
  });

  testWidgets('a table set for a number shows a nail for each still to come', (
    tester,
  ) async {
    final table = LobbyHarness(v2Lobby('detail_seats_8_four_here'));
    await table.pump(tester);
    expect(find.byType(Nail), findsNWidgets(4));
    await pressLikeAFinger(
      tester,
      find.text(TableCopy.playWith.fill({'n': 4})).hitTestable(),
    );
    expect(table.taps, ['play with 4']);
  });

  testWidgets('with reduced motion nothing of it runs once it is up', (
    tester,
  ) async {
    await LobbyHarness(v2Lobby('detail_auto_deck_5'), still: true).pump(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
  });
}
