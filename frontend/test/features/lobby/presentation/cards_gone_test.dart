import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/lobby/domain/cards_gone.dart';

import '../../../helpers/table_setup.dart';

// No card leaves the table unseen, and every phone says which of the last
// game's cards are missing.

const _dealt = {
  'Werewolf': 2,
  'Seer': 1,
  'Drunk': 1,
  'Insomniac': 1,
  'Villager': 3,
};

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
    expect(gone({...all, RoleId.drunk: 0}), 'No Drunk');
    expect(
      gone({...all, RoleId.drunk: 0, RoleId.insomniac: 0}),
      'No Drunk, no Insomniac',
    );
    expect(gone({...all, RoleId.werewolf: 1}), 'Only 1 Werewolf');
    expect(
      gone({...all, RoleId.werewolf: 1, RoleId.drunk: 0}),
      'Only 1 Werewolf, no Drunk',
    );
    expect(gone({...all, RoleId.villager: 1}), isNull, reason: 'its number');
    expect(gone({...all, RoleId.villager: 0}), 'No Villager');
    expect(gone({...all, RoleId.hunter: 1}), isNull, reason: 'one came');
    expect(
      cardsGone(const {'Seer': 1, 'Villager': 3}, const {}),
      isNull,
      reason: 'no cards yet',
    );
    expect(gone({RoleId.hunter: 9}), isNull, reason: 'another set');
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
      final line = find.text('No Drunk, no Hunter');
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
        'dealt': roles,
      };
      final after = v2Lobby('use_offer');
      (after['settings'] as Map)['dealt'] = roles;
      final setup = await TableSetup.pump(tester, lobby: before, viewer: 'Ben');
      final drunk = find.byWidgetPredicate(
        (w) => w is RoleCard && w.role == RoleId.drunk,
      );
      expect(drunk, findsOneWidget);
      final from = tester.getCenter(drunk);
      setup.event({
        'type': 'lobby_update',
        'data': {...after, 'rev': (before['rev'] as int) + 1},
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      if (still) {
        expect(drunk, findsNothing);
      } else {
        expect(tester.getCenter(drunk).dy, lessThan(from.dy));
        final line = find.byType(AnimatedSize);
        final words = find.descendant(of: line, matching: find.byType(Text));
        expect(words, findsOneWidget);
        for (
          var ms = 160;
          tester.any(drunk) && ms < Motion.scene.inMilliseconds * 0.6;
          ms += 40
        ) {
          expect(tester.getSize(line).height, 0, reason: 'at $ms ms');
          await tester.pump(const Duration(milliseconds: 40));
        }
        await setup.settle(tester);
        expect(tester.getSize(line).height, greaterThan(0));
        expect(drunk, findsNothing);
      }
      await setup.close(tester);
    }
  });

  testWidgets('02: a friend joins and a second Villager comes: the one on the '
      'table stays in sight; a card of a new kind drops in', (tester) async {
    final after = v2Lobby('use_offer');
    final all = {
      ...after['deck_cards'] as Map<String, dynamic>,
      'Villager': 2,
      'Drunk': 1,
    };
    Map<String, dynamic> setOf(Map<String, dynamic> roles, int rev) => {
      ...after,
      'rev': (after['rev'] as int) + rev,
      'settings': {...after['settings'] as Map, 'roles': roles},
      'deck_cards': roles,
    };
    final setup = await TableSetup.pump(
      tester,
      lobby: setOf({...all, 'Villager': 1}..remove('Drunk'), 0),
      viewer: 'Ben',
    );
    Finder card(RoleId role) =>
        find.byWidgetPredicate((w) => w is RoleCard && w.role == role);
    double seen(RoleId role) => tester
        .widgetList<FadeTransition>(
          find.ancestor(of: card(role), matching: find.byType(FadeTransition)),
        )
        .fold(1, (least, fade) => math.min(least, fade.opacity.value));
    expect(seen(RoleId.villager), 1);
    expect(card(RoleId.drunk), findsNothing);

    setup.event({'type': 'lobby_update', 'data': setOf(all, 1)});
    await tester.pump();
    for (var ms = 0; ms <= 480; ms += 80) {
      expect(seen(RoleId.villager), 1, reason: 'at $ms ms');
      if (ms <= 160) expect(seen(RoleId.drunk), 0, reason: 'at $ms ms');
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(tester.widget<RoleCard>(card(RoleId.villager)).count, 2);
    await setup.settle(tester);
    expect(seen(RoleId.drunk), 1);
    await setup.close(tester);
  });
}
