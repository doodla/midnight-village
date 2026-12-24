import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/clock_candle.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/vote_table.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/shell_setup.dart';

// The vote (09) made ahead while the talk (08) is quiet (`NextScreen`),
// through the real shell: from the table's public names alone, out of reach
// until the server says the vote is open, one screen at most, brought up to
// date or thrown away as the table changes; and the board, the banner and
// its candle one thing through the change.

const _ms = Duration(milliseconds: 1);

Map<String, dynamic> _copy(Map<String, dynamic> me) =>
    jsonDecode(jsonEncode(me)) as Map<String, dynamic>;

Future<void> _quiet(WidgetTester tester, [int steps = 40]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(_ms * 50);
  }
}

Future<ShellSetup> _atTalk(
  WidgetTester tester, {
  String sample = 'me_talk_ready',
  double textScale = 1,
  bool madeAhead = true,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(sample),
    learned: Cue.values.toSet(),
    textScale: textScale,
    madeAhead: madeAhead,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  await _quiet(tester);
  expect(find.byType(TalkScreen), findsOneWidget);
  return s;
}

Future<void> _voteBegins(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    if (tester.any(find.byType(VoteScreen)) && _reachable(tester)) return;
    await tester.pump(_ms * 5);
  }
  fail('the vote never came');
}

/// Whether the vote is the screen a finger reaches.
bool _reachable(WidgetTester tester) => find
    .byType(VoteScreen)
    .hitTestable(at: const Alignment(0, 0.99))
    .evaluate()
    .isNotEmpty;

List<String> _names(WidgetTester tester) => [
  for (final slip in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
    slip.name,
];

void main() {
  group('what it is made from', () {
    final talk = recordedMe('me_talk_ready');
    VoteAhead of(Map<String, dynamic> me) => VoteAhead.of(GameMe.fromJson(me));

    test('is the same whatever this phone was dealt, saw and tapped', () {
      final other = _copy(talk)
        ..['your_role'] = {'original_role': 'Werewolf'}
        ..['night_results'] = <Object>[]
        ..['ready'] = false
        ..['deadline'] = '2024-03-07T21:40:00Z';
      (other['progress'] as Map)
        ..['done'] = 0
        ..['pending'] = [27, 28, 29, 30, 31];
      expect(of(other), of(talk));
      expect(of(other).hashCode, of(talk).hashCode);
    });

    test('is what the server opens the vote with', () {
      for (final (before, after) in [
        ('me_talk_ready', 'me_voting_unpicked'),
        ('me_talk_ten', 'me_voting_ten'),
      ]) {
        final ahead = of(recordedMe(before));
        final open = GameMe.fromJson(recordedMe(after));
        expect(ahead.playerId, open.playerId);
        expect(ahead.voteTargets, open.voteTargets);
        expect(ahead.practiceIds, open.practiceIds);
        expect(ahead.progress, open.progress);
        expect(ahead.myVote, isNull);
        expect(
          [for (final s in ahead.seats) (s.id, s.name)],
          [for (final s in open.seats) (s.id, s.name)],
        );
      }
    });

    test('is another with a rename or a player gone', () {
      final renamed = _copy(talk);
      ((renamed['players'] as List)[1] as Map)['display_name'] = 'Benedikt';
      expect(of(renamed), isNot(of(talk)));
      final gone = _copy(talk);
      (gone['progress'] as Map)
        ..['needed'] = 4
        ..['pending'] = [28, 29, 30]
        ..['gone'] = [31];
      expect(of(gone), isNot(of(talk)));
    });
  });

  testWidgets('off, nothing is made during the talk', (tester) async {
    final s = await _atTalk(tester, madeAhead: false);
    expect(find.byType(VoteScreen), findsNothing);
    await s.close(tester);
  });

  testWidgets('during the talk it is out of reach: no touch, no focus, no '
      'words to a screen reader, no request, no buzz, nothing that runs', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final buzzes = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method.startsWith('Haptic')) buzzes.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final s = await _atTalk(tester);
    expect(find.byType(VoteScreen), findsOneWidget);
    expect(find.byType(VoteSlip), findsNWidgets(5));
    final asked = s.http.requests.where((r) => r.method == 'POST').length;

    final headline = VoteCopy.headline.toString();
    expect(
      find.semantics.byPredicate((node) => node.label.contains(headline)),
      findsNothing,
    );
    expect(
      find.semantics.byPredicate(
        (node) => node.label.contains(VoteCopy.noOne.toString()),
      ),
      findsNothing,
    );

    final vote = tester.element(find.byType(VoteScreen));
    for (final slip in find.byType(VoteSlip).evaluate()) {
      final box = slip.renderObject! as RenderBox;
      final result = tester.hitTestOnBinding(
        box.localToGlobal(box.size.center(Offset.zero)),
      );
      expect(
        result.path.map((e) => e.target),
        isNot(contains(vote.renderObject)),
      );
      expect(TickerMode.valuesOf(slip).enabled, isFalse);
    }
    for (final node in FocusManager.instance.rootScope.traversalDescendants) {
      expect(
        node.context?.findAncestorWidgetOfExactType<VoteScreen>(),
        isNull,
        reason: '$node',
      );
    }
    await _quiet(tester);
    expect(s.http.requests.where((r) => r.method == 'POST').length, asked);
    expect(buzzes, isEmpty);
    await s.close(tester);
    semantics.dispose();
  });

  testWidgets('a rename, and a player gone, are in it when the vote opens; '
      'one screen at most', (tester) async {
    final s = await _atTalk(tester);
    expect(_names(tester), contains('Ben'));
    final renamed = _copy(s.me);
    ((renamed['players'] as List)[1] as Map)['display_name'] = 'Benedikt';
    s
      ..answerMe(renamed)
      ..resume();
    await s.settle(tester);
    await _quiet(tester);
    expect(find.byType(VoteScreen), findsOneWidget);
    expect(_names(tester), contains('Benedikt'));
    expect(_names(tester), isNot(contains('Ben')));
    await s.close(tester);
  });

  for (final (what, change) in <(String, void Function(WidgetTester))>[
    (
      'the window size',
      (tester) => tester.view.physicalSize = const Size(360, 740),
    ),
    (
      'the text size',
      (tester) => tester.platformDispatcher.textScaleFactorTestValue = 1.3,
    ),
    (
      'reduce motion',
      (tester) => tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true),
    ),
  ]) {
    testWidgets('$what changing leaves the vote fit for the phone as it is '
        'now', (tester) async {
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final s = await _atTalk(tester);
      change(tester);
      await _quiet(tester);
      expect(find.byType(VoteScreen), findsOneWidget);
      s
        ..answerMe(recordedMe('me_voting_unpicked'))
        ..resume();
      await _voteBegins(tester);
      await tester.pump(Motion.voteOpens + _ms * 20);
      await tester.pump();
      expect(find.byType(TalkScreen), findsNothing);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(VoteScreen)), tester.view.physicalSize);
      await s.close(tester);
    });
  }

  testWidgets('the board and the candle are one thing through the change, '
      'and stay where they are', (tester) async {
    final s = await _atTalk(tester);
    final candle = tester.state(find.byType(ClockCandle).first);
    final at = tester.getRect(find.byType(BoardFrame).first);
    s
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    await _voteBegins(tester);
    for (var i = 0; i < Motion.voteOpens.inMilliseconds; i += 40) {
      expect(tester.state(find.byType(ClockCandle)), same(candle));
      await tester.pump(_ms * 40);
    }
    await tester.pump();
    expect(find.byType(TalkScreen), findsNothing);
    expect(tester.state(find.byType(ClockCandle)), same(candle));
    expect(tester.getRect(find.byType(BoardFrame)), at);
    await s.close(tester);
  });

  testWidgets('ten players: every slip is there, whole, at the end', (
    tester,
  ) async {
    final s = await _atTalk(tester, sample: 'me_talk_ten');
    s
      ..answerMe(recordedMe('me_voting_ten'))
      ..resume();
    await _voteBegins(tester);
    await tester.pump(Motion.voteOpens + _ms * 20);
    await tester.pump();
    expect(find.byType(VoteSlip), findsNWidgets(10));
    expect(find.byType(TalkScreen), findsNothing);
    await s.close(tester);
  });

  testWidgets('large text, the board in another place: it plays as without, '
      'and lands whole', (tester) async {
    final s = await _atTalk(tester, textScale: 2);
    s
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    await _voteBegins(tester);
    await tester.pump(Motion.voteOpens + _ms * 20);
    await tester.pump();
    expect(find.byType(TalkScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await s.close(tester);
  });

  testWidgets('the vote\'s /me/ late: it opens at once, and a slip tapped '
      'before it is given to the game when it comes', (tester) async {
    final s = await _atTalk(tester);
    s.answerPost('/vote/', 'game/vote_picked');
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    await _voteBegins(tester);
    await tester.pump(Motion.voteOpens + _ms * 20);
    await tester.pump();
    expect(find.byType(VoteSlip), findsNWidgets(5));
    await pressLikeAFinger(tester, voteRow('Ben'));
    await tester.pump();
    VoteSlip slip() => tester.widget(find.widgetWithText(VoteSlip, 'Ben'));
    expect(slip().picked, isTrue);
    expect(s.posts('/vote/'), 0, reason: 'nothing before the game is here');
    held.releaseAll();
    await tester.pump();
    await tester.pump(_ms * 10);
    await tester.pump();
    expect(s.posts('/vote/'), 1);
    expect(slip().picked, isTrue);
    await s.settle(tester);
    await s.close(tester);
  });

  testWidgets('a slip takes a touch from the first moment it is there', (
    tester,
  ) async {
    final s = await _atTalk(tester);
    s
      ..answerPost('/vote/', 'game/vote_picked')
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    await _voteBegins(tester);
    await tester.pump(Motion.voteOpens * 0.9);
    await pressLikeAFinger(tester, voteRow('Ben'));
    await tester.pump();
    expect(s.posts('/vote/'), 1);
    await s.settle(tester);
    await s.close(tester);
  });
}
