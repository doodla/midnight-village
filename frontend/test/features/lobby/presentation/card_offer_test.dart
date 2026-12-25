import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/lobby/domain/card_offer.dart';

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

  for (final (what, tapped) in [
    ('the button', () => find.text(take)),
    ('the lifted card', () => _lifted(RoleId.villager)),
  ]) {
    testWidgets('02: $what takes the offered card out in one tap, and a quick '
        'second tap does nothing', (tester) async {
      final setup = await TableSetup.pump(
        tester,
        lobby: _tooMany(),
        viewer: 'Tia',
      );
      expect(find.text(take), findsOneWidget);
      expect(find.text(DeckCopy.removeCard), findsNothing);
      expect(_lifted(RoleId.villager), findsOneWidget);
      expect(find.byType(SignDisc), findsOneWidget);
      setup.http.answer('POST', setup.offerPath, offerUsed(setup.lobby!));

      final at = tester.getCenter(tapped());
      for (var tap = 0; tap < 2; tap++) {
        final finger = await tester.startGesture(at);
        await tester.pump(fingerFrame);
        await finger.up();
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump(kDoubleTapTimeout);
      await setup.settle(tester);

      expect(setup.offersSent, [villager]);
      expect(setup.posts('start/'), isEmpty);
      expect(setup.patches, isEmpty);
      expect(find.text(TableCopy.scan), findsOneWidget, reason: 'still 02');
      expect(find.text(TableCopy.start), findsOneWidget);
      expect(_lifted(RoleId.villager), findsNothing);
      await setup.close(tester);
    });
  }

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
      tester.widget<RoleCard>(_lifted(RoleId.villager)).count,
      2,
      reason: 'both are lifted',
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
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    expect(find.text(TableCopy.start), findsOneWidget);
    await setup.close(tester);
  });

  testWidgets('02: "Play with 7" at a table for eight brings the cards for '
      'seven in the same tap, and stays at the table', (tester) async {
    final setup = await TableSetup.pump(
      tester,
      lobby: v2Lobby('detail_seats_8_seven_here'),
      viewer: 'Tia',
    );
    expect(find.byType(SignDisc), findsNothing, reason: 'one may still come');
    setup.http.answer('POST', setup.offerPath, offerUsed(setup.lobby!));
    await pressLikeAFinger(
      tester,
      find.text(TableCopy.playWith.fill({'n': 7})),
    );
    await setup.settle(tester);
    expect(setup.offersSent, [
      {
        'seats': 7,
        'out': {'Villager': 1},
        'in': <String, int>{},
      },
    ]);
    expect(setup.patches, isEmpty);
    expect(find.text(TableCopy.start), findsOneWidget);
    await setup.close(tester);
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
    String said(Map<RoleId, int> out) => CardOffer(out: out).words;
    expect(said({RoleId.hunter: 1}), 'Take out a Hunter');
    expect(said({RoleId.insomniac: 1}), 'Take out an Insomniac');
    expect(said({RoleId.mason: 2}), 'Take out 2 Masons');
    expect(said({RoleId.villager: 2, RoleId.hunter: 1}), 'Take out 3 cards');
    expect(
      const CardOffer(add: {RoleId.drunk: 1}).words.toString(),
      'Add a Drunk',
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
