import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/features/lobby/domain/card_offer.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/offer_used.dart';
import '../../../helpers/table_setup.dart';

// A friend goes home, or comes, and the host's own deck no longer fits: the
// server offers the cards, 02 lifts them out of the deck, and one tap uses
// them. Never without the tap, and never other cards than were shown.

/// Tia's table for seven, seven here, eleven cards: "Take out a Villager".
Map<String, dynamic> _tooMany() => v2Lobby('settings_seats_lowered');

Finder _lifted(RoleId role) => find.byWidgetPredicate(
  (w) => w is RoleCard && w.size == RoleCardSize.mini && w.role == role,
);

extension on TableSetup {
  String get offerPath => '/lobbies/$code/use-offer/';

  List<Object?> posts(String end) => [
    for (final r in http.requests)
      if (r.method == 'POST' && r.path.endsWith(end)) r.data,
  ];

  List<Object?> get offersSent => [
    for (final data in posts('use-offer/')) (data! as Map)['offer'],
  ];

  /// The server's next lobby.
  void become(Map<String, dynamic> body) {
    lobby = body;
    http.answer('GET', '/lobbies/$code/', body);
  }
}

void main() {
  final take = DeckCopy.takeOut.fill({
    'cards': DeckCopy.aOf.fill({'card': 'Villager'}),
  });
  const villager = {
    'seats': null,
    'out': {'Villager': 1},
    'in': <String, int>{},
  };

  // The finger must land on the control itself, at a phone's size: on a
  // wider, lower window the foot covers the cards.
  Future<TestGesture> land(WidgetTester tester, Finder on) async {
    final at = tester.getCenter(on);
    expect(on.hitTestable(), findsOneWidget);
    return tester.startGesture(at);
  }

  for (final (wide, high) in [(360, 640), (411, 869)]) {
    void phone(WidgetTester tester) {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(wide.toDouble(), high.toDouble());
      addTearDown(tester.view.reset);
    }

    for (final (what, tapped) in [
      ('the button', () => find.text(take)),
      ('the lifted card', () => _lifted(RoleId.villager)),
    ]) {
      testWidgets('02 at $wide: $what uses the offered cards in one tap, and '
          'quick taps after it do nothing', (tester) async {
        phone(tester);
        for (final (answers, gap) in [
          (0, 60),
          (0, 220),
          (70, 120),
          (900, 60),
        ]) {
          final setup = await TableSetup.pump(
            tester,
            lobby: v2Lobby('settings_seats_lowered'),
            viewer: 'Tia',
          );
          await tester.ensureVisible(tapped());
          await setup.settle(tester);
          final held = setup.http.hold(method: 'POST', path: setup.offerPath);
          final after = offerUsed(setup.lobby!);
          setup.http.answer('POST', setup.offerPath, after);
          final at = tester.getCenter(tapped());

          final first = await land(tester, tapped());
          await tester.pump(const Duration(milliseconds: 40));
          await first.up();
          await tester.pump(Duration(milliseconds: math.min(answers, gap)));
          if (answers <= gap) held.release();
          await tester.pump(
            Duration(milliseconds: gap - math.min(answers, gap)),
          );
          for (var more = 0; more < 3; more++) {
            final again = await tester.startGesture(at);
            await tester.pump(const Duration(milliseconds: 40));
            await again.up();
            await tester.pump(const Duration(milliseconds: 150));
          }
          await tester.pump(kDoubleTapTimeout);
          if (answers > gap) held.release();
          await setup.settle(tester);

          final reason = 'answered after $answers ms, tapped again after $gap';
          expect(setup.offersSent, hasLength(1), reason: reason);
          expect(setup.posts('start/'), isEmpty, reason: reason);
          expect(setup.patches, isEmpty, reason: reason);
          expect(find.byType(SheetScaffold), findsNothing, reason: reason);
          expect(find.text(DeckCopy.headline), findsNothing, reason: reason);
          expect(find.text(TableCopy.start), findsOneWidget, reason: reason);
          await setup.close(tester);
        }
      });
    }

    testWidgets('02 at $wide: an offer that changes under the finger is not '
        'used: only the cards shown where it landed are', (tester) async {
      phone(tester);
      for (final tapped in [
        () => find.text(take),
        () => _lifted(RoleId.villager),
      ]) {
        final setup = await TableSetup.pump(
          tester,
          lobby: _tooMany(),
          viewer: 'Tia',
        );
        await tester.ensureVisible(tapped());
        await setup.settle(tester);
        final finger = await land(tester, tapped());
        await tester.pump(const Duration(milliseconds: 40));
        final moved = _tooMany();
        (moved['deal'] as Map)['offer'] = {
          'seats': null,
          'out': {'Villager': 2},
          'in': <String, int>{},
        };
        moved['rev'] = (moved['rev'] as int? ?? 0) + 1;
        setup
          ..become(moved)
          ..event({'type': 'lobby_update', 'data': moved});
        await tester.pump(const Duration(milliseconds: 40));
        expect(_lifted(RoleId.villager), findsNWidgets(2));
        // Another finger that rests on the screen does not make it new.
        final other = await tester.startGesture(const Offset(8, 8), pointer: 9);
        await finger.up();
        await other.up();
        await setup.settle(tester);
        expect(setup.offersSent, isEmpty);
        await setup.close(tester);
      }
    });
  }

  testWidgets('02: "Start the game" answers after a double tap on the cards, '
      'though nothing else draws', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tooMany(),
      viewer: 'Tia',
    );
    setup.http.answer('POST', setup.offerPath, offerUsed(setup.lobby!));
    final at = tester.getCenter(find.text(take));
    final start = '/onuw/lobbies/${setup.code}/start/';
    setup.http.answer('POST', start, const {}, status: 503);
    // Not `pressLikeAFinger`: it draws a frame by itself.
    for (final wait in [150, 2000, 100]) {
      final finger = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 64));
      await finger.up();
      for (var i = 0; i < wait; i += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }
    expect(setup.offersSent, hasLength(1));
    expect(setup.posts('start/'), hasLength(1));
    await setup.close(tester);
  });

  testWidgets('02: "Edit" answers while the offered cards are on a slow way', (
    tester,
  ) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tooMany(),
      viewer: 'Tia',
    );
    final held = setup.http.hold(method: 'POST', path: setup.offerPath);
    setup.http.answer('POST', setup.offerPath, offerUsed(setup.lobby!));
    await pressLikeAFinger(tester, find.text(take));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(DeckCopy.headline), findsOneWidget);
    held.release();
    await setup.settle(tester);
    await setup.close(tester);
  });

  testWidgets('02: a screen reader hears each card that goes, and can read '
      'it', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tooMany(),
      viewer: 'Tia',
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Villager, $take')),
      isSemantics(hasTapAction: true, hasLongPressAction: true),
    );
    await setup.close(tester);
  });

  testWidgets('02: a lost offer never undoes the number the host chose '
      'after it', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: v2Lobby('detail_seats_8_seven_here'),
      viewer: 'Tia',
    );
    setup.http.answer('POST', setup.offerPath, const {}, status: 503);
    final table = ProviderScope.containerOf(
      tester.element(find.byType(AtTableScreen)),
    ).read(lobbyProvider(setup.code).notifier);
    final deal = setup.lobby!['deal'] as Map<String, dynamic>;
    unawaited(table.useOffer(CardOffer.fromJson(deal['offer'])!));
    await setup.settle(tester);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);

    setup.answerPatch(v2Lobby('detail_seats_8_seven_here'));
    unawaited(table.setSeats(8));
    await setup.settle(tester);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    expect(setup.offersSent, hasLength(1));
    await setup.close(tester);
  });

  testWidgets('02: "Edit" stands beside the offer and opens the cards', (
    tester,
  ) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tooMany(),
      viewer: 'Tia',
    );
    await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
    await setup.settle(tester);
    expect(find.text(DeckCopy.headline), findsOneWidget);
    expect(setup.offersSent, isEmpty);
    await setup.close(tester);
  });

  testWidgets('02: the offer changes with the table; a tap on one the server '
      'no longer makes changes nothing and shows the new one', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tooMany(),
      viewer: 'Tia',
    );
    final moved = _tooMany();
    (moved['deal'] as Map)['offer'] = {
      'seats': null,
      'out': {'Villager': 2},
      'in': <String, int>{},
    };
    moved['rev'] = (moved['rev'] as int? ?? 0) + 1;
    setup
      ..become(moved)
      ..http.answer(
        'POST',
        setup.offerPath,
        ContractSamples.map('http/lobby/use_offer_moved'),
        status: 409,
      );
    await pressLikeAFinger(tester, find.text(take));
    await setup.settle(tester);

    expect(setup.offersSent, [villager], reason: 'as shown, once');
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    final two = DeckCopy.takeOut.fill({
      'cards': DeckCopy.manyOf.fill({'n': 2, 'cards': 'Villagers'}),
    });
    expect(find.text(two), findsOneWidget);
    expect(
      _lifted(RoleId.villager),
      findsNWidgets(2),
      reason: 'each a card of its own',
    );
    await setup.close(tester);
  });

  testWidgets('02: an offer that did not arrive says "Try again", which sends '
      'the same one', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: _tooMany(),
      viewer: 'Tia',
    );
    setup.http.answer('POST', setup.offerPath, const {}, status: 503);
    await pressLikeAFinger(tester, find.text(take));
    await setup.settle(tester);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);

    setup.http.answer('POST', setup.offerPath, offerUsed(setup.lobby!));
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await setup.settle(tester);
    expect(setup.offersSent, everyElement(villager));
    expect(
      {for (final data in setup.posts('use-offer/')) (data! as Map)['asked']},
      hasLength(1),
      reason: 'every copy says when it was tapped',
    );
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    expect(find.text(TableCopy.start), findsOneWidget);
    await setup.close(tester);
  });

  testWidgets(
    '02: "Play with 7, 1 fewer Villager" at a table for eight sets the '
    'number and takes the card out, in one tap',
    (tester) async {
      final setup = await TableSetup.pump(
        tester,
        lobby: v2Lobby('detail_seats_8_seven_here'),
        viewer: 'Tia',
      );
      expect(find.byType(SignDisc), findsNothing, reason: 'one may still come');
      final play = find.text('Play with 7, 1 fewer Villager');
      final at = tester.getCenter(play);
      setup.http.answer('POST', setup.offerPath, {
        ...offerUsed(_tooMany()),
        'rev': (setup.lobby!['rev'] as int) + 1,
      });
      final held = setup.http.hold(method: 'POST', path: setup.offerPath);
      await pressLikeAFinger(tester, play);
      await tester.pump(const Duration(milliseconds: 60));
      expect(play, findsNothing, reason: 'before the answer');
      expect(find.text(take), findsNothing);
      held.release();
      // The second half of a double tap does nothing.
      final second = await tester.startGesture(at);
      await tester.pump(const Duration(milliseconds: 40));
      await second.up();
      await setup.settle(tester);
      expect(setup.patches, isEmpty);
      expect(setup.offersSent, [
        {
          'seats': 7,
          'out': {'Villager': 1},
          'in': <String, int>{},
        },
      ]);
      expect(find.text(DeckCopy.headline), findsNothing);
      expect(find.text(TableCopy.start), findsOneWidget);
      await setup.close(tester);
    },
  );

  testWidgets('02: with no cards named the same button only sets the number', (
    tester,
  ) async {
    final lobby = v2Lobby('detail_seats_8_seven_here');
    (lobby['deal'] as Map)['offer'] = null;
    final setup = await TableSetup.pump(tester, lobby: lobby, viewer: 'Tia');
    setup.answerPatch(_tooMany());
    await pressLikeAFinger(
      tester,
      find.text(TableCopy.playWith.fill({'n': 7})),
    );
    await setup.settle(tester);
    expect(setup.patches, [
      {'seats': 7},
    ]);
    expect(setup.offersSent, isEmpty);
    await setup.close(tester);
  });

  test('"Play with 5" names what its tap takes out', () {
    const deck = {RoleId.hunter: 1, RoleId.mason: 2, RoleId.villager: 3};
    String said(Map<RoleId, int> out) =>
        CardOffer(seats: 5, out: out).playWith(5, deck);
    expect(said({RoleId.hunter: 1}), 'Play with 5, no Hunter');
    expect(said({RoleId.mason: 2}), 'Play with 5, no Masons');
    expect(said({RoleId.villager: 1}), 'Play with 5, 1 fewer Villager');
    expect(said({RoleId.villager: 2}), 'Play with 5, 2 fewer Villagers');
    expect(
      said({RoleId.villager: 1, RoleId.hunter: 1}),
      'Play with 5, 2 fewer cards',
    );
  });

  testWidgets('02: a friend more: the card to put in stands beside the deck; a '
      'guest sees none of it', (tester) async {
    for (final host in [true, false]) {
      final lobby = v2Lobby('offer_for_more');
      final guest = ((lobby['players'] as List).last as Map)['user'] as Map;
      final setup = await TableSetup.pump(
        tester,
        lobby: lobby,
        viewer: host ? 'Ana' : guest['display_name'] as String,
      );
      final add = DeckCopy.putIn.fill({
        'cards': DeckCopy.aOf.fill({'card': 'Villager'}),
      });
      expect(find.text(add), host ? findsOneWidget : findsNothing);
      expect(_lifted(RoleId.villager), host ? findsOneWidget : findsNothing);
      await setup.close(tester);
    }
  });

  test('the words name one card, several of one kind, or how many', () {
    const deck = {RoleId.hunter: 1, RoleId.mason: 2, RoleId.villager: 3};
    String said(Map<RoleId, int> out) => CardOffer(out: out).wordsOver(deck);
    expect(said({RoleId.hunter: 1}), 'Take out the Hunter');
    expect(said({RoleId.villager: 1}), 'Take out a Villager');
    expect(said({RoleId.mason: 2}), 'Take out 2 Masons');
    expect(said({RoleId.villager: 2, RoleId.hunter: 1}), 'Take out 3 cards');
    expect(
      const CardOffer(add: {RoleId.insomniac: 1}).wordsOver(deck).toString(),
      'Add an Insomniac',
    );
  });

  test('an offer with a role this phone does not know is no offer', () {
    final offer = (_tooMany()['deal'] as Map)['offer'] as Map<String, dynamic>;
    expect(CardOffer.fromJson(offer)!.out, {RoleId.villager: 1});
    (offer['out'] as Map)['Vampire'] = 1;
    expect(CardOffer.fromJson(offer), isNull);
    expect(CardOffer.fromJson(null), isNull);
  });
}
