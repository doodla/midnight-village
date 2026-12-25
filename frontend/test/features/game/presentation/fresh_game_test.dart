import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/village/friend_house.dart';
import 'package:midnight_village/design_system/village/village_scope.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/live_game.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/fresh_screen.dart';
import '../../../helpers/live_game_setup.dart' show tableOf;
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/whole_game.dart';

typedef _Json = Map<String, dynamic>;

/// No screen of a game is ever stale: each part hears only what it shows
/// (`OwnStage`, `KeptPart`), and here everything that can happen to a game
/// happens, and the screen is each time what it would be with nothing kept,
/// and what a phone that opens the app at that moment gets.
void main() {
  /// Moments this phone has something of its own on: a result just told stays
  /// open for whoever saw it come, and waits under a hold for whoever opens
  /// the app then.
  const ownToThisPhone = {'night: tap action', 'night -> discussion'};

  Future<void> held(WholeGame game, String moment) async {
    final tester = game.tester;
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await game.setup.settle(tester);
      }
    }

    await expectFresh(tester, moment, settle);
    if (ownToThisPhone.contains(moment)) return;
    await expectAsFromScratch(tester, moment, settle);
  }

  Future<void> play(
    WidgetTester tester,
    Future<void> Function(WholeGame game, String moment) after,
  ) async {
    final semantics = tester.ensureSemantics();
    final game = await WholeGame.open(tester);
    await game.play((moment) => after(game, moment));
    semantics.dispose();
    await game.setup.close(tester);
  }

  testWidgets('after every event and every tap of a whole game', (
    tester,
  ) async {
    final moments = <String>{};
    await play(tester, (game, moment) async {
      moments.add(moment);
      await held(game, moment);
    });
    expect(moments, hasLength(greaterThan(15)));
  });

  /// The first moment of each stage, and the stage its counts are of: its table
  /// moves on while this phone hears nothing, and two friends are done.
  const stages = {
    'your card: player_presence': 'look',
    'your card -> night': null,
    'discussion: phase_change': 'talk',
    'voting: phase_change': 'vote',
  };

  _Json counts(String stage, {bool left = false}) => {
    'stage': stage,
    'done': 2,
    'needed': left ? 5 : 6,
    'pending': [108, 111, 112, if (!left) 113],
    'gone': [if (left) 113],
  };

  for (final (way, back) in <(String, void Function(WholeGame game))>[
    ('the socket back', (game) => game.setup.socket(connected: true)),
    ('the app resumed', (game) => game.setup.resume()),
    ('the network back', (game) => game.setup.networkBack()),
  ]) {
    testWidgets('$way, the whole game anew: in every stage', (tester) async {
      final left = {...stages.keys};
      await play(tester, (game, moment) async {
        if (!left.remove(moment)) return;
        final was = game.me;
        final before = screenDrawn(tester);
        game.setup.socket(connected: false);
        await game.setup.settle(tester);
        await held(game, '$moment, the socket down');
        if (stages[moment] case final stage?) {
          game.setup.answerMe({...was, 'progress': counts(stage)});
        } else {
          game.setup.answerMe({...was, 'deadline': '2024-03-07T23:31:12Z'});
        }
        if (way != 'the socket back') {
          game.setup.socket(connected: true);
        }
        back(game);
        await game.setup.settle(tester);
        await held(game, '$moment, $way');
        expect(
          apart(before, screenDrawn(tester)),
          isNotEmpty,
          reason: '$moment: what happened meanwhile is not on the screen',
        );
        game.setup.answerMe(was);
        game.setup.resume();
        await game.setup.settle(tester);
        await held(game, '$moment, as it was');
      });
      expect(left, isEmpty);
    });
  }

  testWidgets('a player leaves, in the talk and in the vote', (tester) async {
    final left = {'discussion: phase_change', 'voting: phase_change'};
    await play(tester, (game, moment) async {
      if (!left.remove(moment)) return;
      final before = screenDrawn(tester);
      game.setup.ws.addServerEvent(
        jsonEncode({
          'type': 'progress',
          ...counts(stages[moment]!, left: true),
        }),
      );
      await game.setup.settle(tester);
      // Drawn only in a change, so no picture of the screen tells.
      expect(
        tester.widget<VillageScope>(find.byType(VillageScope)).homes,
        contains(HouseLight.out),
      );
      await held(game, '$moment, one gone');
      expect(apart(before, screenDrawn(tester)), isNotEmpty);
    });
    expect(left, isEmpty);
  });

  testWidgets('a screen the game has moved past stays as it last was', (
    tester,
  ) async {
    const alone = Key('a leaving screen');
    final screens = <String, Widget Function(WholeGame game, LiveGame now)>{
      'your card': (game, now) =>
          YourCardScreen(key: alone, game: now, gameId: game.setup.gameId),
      'discussion': (game, now) =>
          TalkScreen(key: alone, game: now, gameId: game.setup.gameId),
      'voting': (game, now) =>
          VoteScreen(key: alone, game: now, gameId: game.setup.gameId),
    };
    final left = {...screens.keys};
    OverlayEntry? up;
    var last = <Drawn>[];
    await play(tester, (game, moment) async {
      final [stage, ...next] = moment.split(' -> ');
      if (up case final entry? when next.isNotEmpty) {
        expect(
          apart(last, drawnBesideClock(tester, find.byKey(alone))),
          isEmpty,
          reason: '$moment: the leaving screen changed',
        );
        entry
          ..remove()
          ..dispose();
        up = null;
        await tester.pump();
      }
      final now = next.isEmpty ? stage.split(':').first : next.first;
      if (screens[now] case final screen? when left.remove(now)) {
        final live = game.live;
        final entry = up = OverlayEntry(builder: (_) => screen(game, live));
        Overlay.of(tester.element(find.byType(TableShell))).insert(entry);
        await game.setup.settle(tester);
        await game.setup.settle(tester);
      }
      if (up != null) last = drawnBesideClock(tester, find.byKey(alone));
    });
    expect(left, isEmpty);
  });

  testWidgets('the table plays a second game, on the same phone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final game = await WholeGame.open(tester);
    final first = game.me;
    final setup = game.setup;
    await game.play((_) async {});
    const id = '00000000-0000-4000-a000-000000000099';
    final second = {
      ...first,
      'game_id': id,
      'stage': 'look.000000000099',
      'your_role': {'original_role': 'Villager'},
    };
    setup.answerResults();
    setup.http.answer('GET', '/onuw/games/$id/me/', second);
    setup.answerTable(tableOf(second));
    setup.resume();
    for (var i = 0; i < 20; i++) {
      await setup.settle(tester);
    }
    expect(setup.screenOn(tester), AppScreen.yourCard);
    await held(game, 'the second game is dealt');
    setup.ws.addServerEvent(
      jsonEncode({
        'type': 'progress',
        'stage': 'look',
        'done': 1,
        'needed': 6,
        'pending': [108, 109, 111, 112, 113],
        'gone': <int>[],
      }),
    );
    await setup.settle(tester);
    await held(game, 'the second game: a friend is ready');
    semantics.dispose();
    await setup.close(tester);
  });
}
