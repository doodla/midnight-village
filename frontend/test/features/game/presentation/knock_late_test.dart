import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/shell_setup.dart';

// A knock for the last one as they press Ready themselves: the vote opens
// under the finger, and the name that lies there is not picked (`TappedLast`).

const _ms = Duration(milliseconds: 1);

/// The talk of a phone that is ready, [pending] still to go.
Map<String, dynamic> _talk(List<int> pending) {
  final me = recordedMe('me_talk_ready');
  final seats = _seats(me).length;
  return withValues(me, {
    'ready': true,
    'progress': {
      'stage': 'talk',
      'done': seats - pending.length,
      'needed': seats,
      'pending': pending,
      'gone': <int>[],
    },
  });
}

List<int> _seats(Map<String, dynamic> me) => [
  for (final player in me['players'] as List)
    (player as Map)['player_id'] as int,
];

void main() {
  const esme = 31;
  final name = find.byWidgetPredicate((w) => w is NameTag && w.name == 'Esme');

  Future<(ShellSetup, Offset)> waiting(WidgetTester tester, Size size) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await ShellSetup.pump(
      tester,
      _talk([esme]),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    s.answerPost('/vote/', 'game/vote_locked');
    return (s, tester.getCenter(name));
  }

  /// To the first picture that shows the vote.
  Future<void> theVote(WidgetTester tester, ShellSetup s) async {
    s
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    for (var i = 0; i < 100 && s.screenOn(tester) != AppScreen.vote; i++) {
      await tester.pump(_ms * 5);
    }
    expect(s.screenOn(tester), AppScreen.vote);
    await tester.pump(fingerFrame);
  }

  for (final size in const [Size(360, 640), Size(390, 844), Size(411, 915)]) {
    final phone = '${size.width.round()} wide';

    for (final after in [0, 100, 250, 450]) {
      testWidgets(
        '$phone: a knock $after ms after the vote came picks nobody',
        (tester) async {
          final (s, _) = await waiting(tester, size);
          // Its middle may lie between two rows of the vote.
          final tag = tester.getRect(name).deflate(3);
          await theVote(tester, s);
          await tester.pump(_ms * after);
          for (final at in [tag.center, tag.topCenter, tag.bottomCenter]) {
            await (await tester.startGesture(at)).up();
          }
          await tester.pump(_ms * 100);
          expect(s.posts('/vote/'), 0);
          await s.close(tester);
        },
      );
    }

    testWidgets('$phone: nor when the table heard first that they are ready', (
      tester,
    ) async {
      final (s, at) = await waiting(tester, size);
      s.ws.addServerEvent(GameEvents.ownView(_talk([])));
      await tester.pump(_ms * 50);
      await theVote(tester, s);
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 100);
      expect(s.posts('/vote/'), 0);
      await s.close(tester);
    });
  }

  testWidgets('a finger held on the name as the vote comes picks nobody', (
    tester,
  ) async {
    for (final after in [0, 70, 300, 900]) {
      final (s, at) = await waiting(tester, const Size(360, 640));
      final finger = await tester.startGesture(at);
      await theVote(tester, s);
      await tester.pump(_ms * after);
      await finger.up();
      await tester.pump(_ms * 400);
      expect(s.posts('/vote/'), 0);
      await s.close(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('half a second on, a tap there is a pick', (tester) async {
    final (s, _) = await waiting(tester, const Size(360, 640));
    final tag = tester.getRect(name).deflate(3);
    await theVote(tester, s);
    await tester.pump(_ms * 500);
    for (final at in [tag.center, tag.topCenter, tag.bottomCenter]) {
      await pressAtLikeAFinger(tester, at);
    }
    await tester.pump(_ms * 100);
    expect(s.posts('/vote/'), greaterThan(0));
    await s.close(tester);
  });
}
