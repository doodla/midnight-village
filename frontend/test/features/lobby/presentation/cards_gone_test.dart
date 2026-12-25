import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/lobby/domain/cards_gone.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

// No card leaves the table unseen: the app's own cards lift too before they
// go, and every phone says which of the last game's cards are missing.

const _dealt = {
  'Werewolf': 2,
  'Seer': 1,
  'Drunk': 1,
  'Insomniac': 1,
  'Villager': 3,
};

/// The app's Classic for six with five here: the Drunk and the Insomniac come.
Map<String, dynamic> _automatic() => v2Lobby('offer_automatic');

void main() {
  String? gone(Map<RoleId, int> cards) => cardsGone(_dealt, cards)?.toString();

  const all = {
    RoleId.werewolf: 2,
    RoleId.seer: 1,
    RoleId.drunk: 1,
    RoleId.insomniac: 1,
    RoleId.villager: 3,
  };

  test('the line names the cards wholly gone, and how many stay of two', () {
    expect(gone(all), isNull);
    expect(gone({...all, RoleId.drunk: 0}), 'No Drunk this time');
    expect(
      gone({...all, RoleId.drunk: 0, RoleId.insomniac: 0}),
      'No Drunk, no Insomniac this time',
    );
    expect(gone({...all, RoleId.werewolf: 1}), 'Only 1 Werewolf this time');
    expect(
      gone({...all, RoleId.werewolf: 1, RoleId.drunk: 0}),
      'Only 1 Werewolf, no Drunk this time',
    );
    expect(gone({...all, RoleId.villager: 1}), isNull, reason: 'its number');
    expect(gone({...all, RoleId.villager: 0}), 'No Villager this time');
    expect(gone({...all, RoleId.hunter: 1}), isNull, reason: 'one came');
    expect(gone(const {}), isNull, reason: 'another set');
    expect(cardsGone(const {}, all), isNull, reason: 'no game before');
  });

  for (final host in [true, false]) {
    testWidgets('02: ${host ? 'the host' : 'a guest'} reads which cards are '
        'missing, over the row, and none of them is in it', (tester) async {
      final lobby = v2Lobby('use_offer');
      lobby['settings'] = {
        ...lobby['settings'] as Map<String, dynamic>,
        'dealt': {
          ...lobby['deck_cards'] as Map<String, dynamic>,
          'Drunk': 1,
          'Hunter': 1,
        },
      };
      final setup = await TableSetup.pump(
        tester,
        lobby: lobby,
        viewer: host ? 'Ana' : 'Ben',
      );
      final line = find.text('No Drunk, no Hunter this time');
      expect(line, findsOneWidget);
      final row = find.byType(RoleCard);
      expect(
        tester.getBottomLeft(line).dy,
        lessThanOrEqualTo(tester.getTopLeft(row.first).dy),
      );
      final shown = [for (final c in tester.widgetList<RoleCard>(row)) c.role];
      expect(shown, isNot(contains(RoleId.drunk)));
      expect(shown, isNot(contains(RoleId.hunter)));
      await setup.close(tester);
    });
  }

  testWidgets('02: "Play with 5" lifts what leaves the app\'s own cards; one '
      'more tap takes it and the number changes with it', (tester) async {
    final lobby = _automatic();
    final offer = (lobby['deal'] as Map)['offer'] as Map<String, dynamic>;
    final setup = await TableSetup.pump(tester, lobby: lobby, viewer: 'Ana');
    Finder lifted() => find.byWidgetPredicate(
      (w) => w is RoleCard && w.size == RoleCardSize.mini,
    );
    final play = find.text(TableCopy.playWith.fill({'n': 5}));
    expect(lifted(), findsNothing);

    await pressLikeAFinger(tester, play);
    await setup.settle(tester);
    final out = (offer['out'] as Map).values.fold<int>(
      0,
      (n, of) => n + (of as int),
    );
    expect(lifted(), findsNWidgets(out), reason: 'only those that go');
    expect(play, findsNothing);
    expect(
      setup.http.requests.where((r) => r.method != 'GET'),
      isEmpty,
      reason: 'nothing has changed yet',
    );

    final path = '/lobbies/${setup.code}/use-offer/';
    setup.http.answer('POST', path, v2Lobby('use_offer_automatic'));
    final take = DeckCopy.takeOut.fill({
      'cards': DeckCopy.someCards.fill({'n': out}),
    });
    await pressLikeAFinger(tester, find.text(take));
    await setup.settle(tester);
    final sent = setup.http.requests.singleWhere((r) => r.path.endsWith(path));
    expect((sent.data! as Map)['offer'], offer);
    expect(lifted(), findsNothing);
    await setup.close(tester);
  });

  testWidgets('02: a card that goes is seen going; with reduced motion it is '
      'just gone', (tester) async {
    for (final still in [false, true]) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final before = v2Lobby('use_offer');
      final roles = {
        ...before['deck_cards'] as Map<String, dynamic>,
        'Drunk': 1,
      };
      before['settings'] = {
        ...before['settings'] as Map<String, dynamic>,
        'roles': roles,
      };
      final setup = await TableSetup.pump(tester, lobby: before, viewer: 'Ben');
      final drunk = find.byWidgetPredicate(
        (w) => w is RoleCard && w.role == RoleId.drunk,
      );
      expect(drunk, findsOneWidget);
      final from = tester.getCenter(drunk);
      setup.event({
        'type': 'lobby_update',
        'data': {...v2Lobby('use_offer'), 'rev': (before['rev'] as int) + 1},
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      if (still) {
        expect(drunk, findsNothing);
      } else {
        expect(tester.getCenter(drunk).dy, lessThan(from.dy));
        await setup.settle(tester);
        expect(drunk, findsNothing);
      }
      await setup.close(tester);
    }
  });
}
