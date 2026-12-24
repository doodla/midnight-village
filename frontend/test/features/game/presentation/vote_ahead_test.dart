import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/made_ahead.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/feel/stays.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_stands.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/design_system/teach/cue_wave.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/domain/vote_table.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/next_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/frame_pixels.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/shell_setup.dart';

// The vote (09) made ahead while the talk (08) is quiet (`NextScreen`),
// through the real shell: from the table's public names alone, out of reach
// until the server says the vote is open, one screen at most, brought up to
// date or thrown away as the table changes; the board and the light one
// thing through the change; and nothing a finger held open is seen in it.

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
  Set<Cue>? learned,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe(sample),
    learned: learned ?? Cue.values.toSet(),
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

bool _reachable(WidgetTester tester) => find
    .byType(VoteScreen)
    .hitTestable(at: const Alignment(0, 0.99))
    .evaluate()
    .isNotEmpty;

Iterable<VoteSlip> _slips(WidgetTester tester) =>
    tester.widgetList<VoteSlip>(find.byType(VoteSlip));

List<String> _names(WidgetTester tester) => [
  for (final slip in _slips(tester)) slip.name,
];

Map<String, dynamic> _named(String sample, String ben) {
  final body = _copy(recordedMe(sample));
  ((body['players'] as List)[1] as Map)['display_name'] = ben;
  return body;
}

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

  group('the screen named next', () {
    GameMe me(String sample, [void Function(Map<String, dynamic>)? change]) {
      final body = _copy(recordedMe(sample));
      change?.call(body);
      return GameMe.fromJson(body);
    }

    late NextScreen next;
    setUp(() => next = NextScreen());
    SceneAhead<String>? of(
      GameMe me, {
      AppScreen shown = AppScreen.talk,
      CardBack back = CardBack.moon,
      WerewolfPortrait? portrait,
    }) => next.of(
      shown,
      me,
      stageOf: (screen) => screen.name,
      back: back,
      portrait: portrait,
    );

    test('is the same widget while nothing it shows changes', () {
      final first = of(me('me_talk_ready'));
      final ready = of(me('me_talk_ready', (me) => me['ready'] = false));
      expect(first!.stage, AppScreen.vote.name);
      expect(ready!.child, same(first.child));
    });

    test('is another with another card back, a friend joining or leaving, '
        'or a new game', () {
      final first = of(me('me_talk_ready'))!.child;
      final back = of(me('me_talk_ready'), back: CardBack.window)!.child;
      expect(back, isNot(same(first)));
      final joined = of(
        me('me_talk_ready', (me) {
          final players = me['players'] as List;
          players.add({
            ..._copy(players.last as Map<String, dynamic>),
            'id': 999,
            'display_name': 'Late Lena',
          });
        }),
        back: CardBack.window,
      )!.child;
      expect(joined, isNot(same(back)));
      final fewer = of(me('me_talk_ready'), back: CardBack.window)!.child;
      expect(fewer, isNot(same(joined)));
      final game = of(
        me('me_talk_ready', (me) => me['game_id'] = 'another'),
        back: CardBack.window,
      )!.child;
      expect(game, isNot(same(fewer)));
    });

    test('is none outside the talk or for another player, and is let go when '
        'the game moves on', () {
      final talk = me('me_talk_ready');
      final id = talk.gameId;
      AuthState auth(int id) =>
          AuthAuthenticated(User(id: id, displayName: 'Someone'));
      final mine = auth(talk.playerId);
      of(talk);
      expect(next.opening(id, mine), isNotNull);
      expect(next.opening('another', mine), isNull);
      expect(next.opening(id, auth(talk.playerId + 1)), isNull);
      expect(of(talk, shown: AppScreen.nightBoard), isNull);
      expect(next.opening(id, mine), isNull);
      of(talk);
      expect(of(me('me_voting_unpicked')), isNull);
      expect(of(me('me_voting_unpicked'), shown: AppScreen.end), isNull);
      expect(next.opening(id, mine), isNull);
    });
  });

  testWidgets('settling builds nothing of the vote again', (tester) async {
    final s = await _atTalk(tester, sample: 'me_talk_ten');
    s
      ..answerMe(recordedMe('me_voting_ten'))
      ..resume();
    await _voteBegins(tester);
    for (var i = 40; i < Motion.ballotOpens.inMilliseconds; i += 40) {
      await tester.pump(_ms * 40);
    }
    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) {
      var inVote = false;
      element.visitAncestorElements((above) {
        inVote = above.widget is VoteScreen;
        return !inVote;
      });
      if (inVote) built.add('${element.widget.runtimeType}');
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.pump(_ms * 60);
    debugOnRebuildDirtyWidget = null;
    await tester.pump();
    expect(find.byType(TalkScreen), findsNothing);
    expect(
      built.where((type) => type == 'VoteSlip' || type == 'ScreenFrame'),
      isEmpty,
    );
    expect(built.length, lessThan(12), reason: '$built');
    await s.close(tester);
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

  testWidgets('a rename and a player gone in the talk are in it when the vote '
      'opens, before its /me/; one screen at most', (tester) async {
    final s = await _atTalk(tester);
    expect(_names(tester), contains('Ben'));
    Future<void> told(Map<String, dynamic> me) async {
      s
        ..answerMe(me)
        ..resume();
      await s.settle(tester);
      await _quiet(tester);
    }

    void upToDate(String when, {int gone = 1}) {
      expect(find.byType(VoteScreen), findsOneWidget, reason: when);
      expect(_names(tester), contains('Benedikt'), reason: when);
      expect(_names(tester), isNot(contains('Ben')), reason: when);
      expect(
        [
          for (final slip in _slips(tester))
            if (slip.state == TagState.gone) slip.name,
        ],
        hasLength(gone),
        reason: when,
      );
    }

    final talk = _named('me_talk_ready', 'Benedikt');
    await told(talk);
    upToDate('renamed', gone: 0);
    (talk['progress'] as Map)
      ..['needed'] = 4
      ..['pending'] = [28, 29, 30]
      ..['gone'] = [31];
    await told(talk);
    upToDate('in the talk');
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s
      ..answerMe(_named('me_voting_unpicked', 'Benedikt'))
      ..resume();
    await _voteBegins(tester);
    upToDate('as it opens');
    await tester.pump(Motion.voteOpens + _ms * 20);
    await tester.pump();
    expect(find.byType(TalkScreen), findsNothing);
    upToDate('open');
    held.releaseAll();
    await s.settle(tester);
    await s.close(tester);
  });

  testWidgets('a rename that comes with the vote itself is in its first frame, '
      'and nothing of the old name is left', (tester) async {
    final s = await _atTalk(tester);
    s
      ..answerMe(_named('me_voting_unpicked', 'Benedikt'))
      ..resume();
    await _voteBegins(tester);
    expect(_names(tester), contains('Benedikt'));
    expect(_names(tester), isNot(contains('Ben')));
    await tester.pump(Motion.voteOpens + _ms * 20);
    await tester.pump();
    expect(voteRow('Benedikt').hitTestable(), findsOneWidget);
    expect(find.byType(TalkScreen), findsNothing);
    await s.close(tester);
  });

  testWidgets('the ten slips are made one at a time, each in a frame of its '
      'own', (tester) async {
    final s = await _atTalk(tester, sample: 'me_talk_ten');
    tester.view.physicalSize = const Size(392, 844);
    await tester.pump();
    final there = [_slips(tester).length];
    for (var i = 0; i < 40; i++) {
      await tester.pump(_ms * 50);
      there.add(_slips(tester).length);
    }
    expect(there.first, 0, reason: 'thrown away with the size');
    expect(there.last, 10);
    for (var i = 1; i < there.length; i++) {
      expect(there[i] - there[i - 1], inInclusiveRange(0, 1), reason: '$there');
    }
    await s.close(tester);
  });

  testWidgets('a phone that has learned nothing: the slips lie still and teach '
      'nothing until the vote is open, then nudge', (tester) async {
    final s = await _atTalk(tester, learned: const {});
    bool nudging() => tester
        .widgetList<CueWave>(
          find.descendant(
            of: find.byType(VoteScreen),
            matching: find.byType(CueWave),
          ),
        )
        .any((wave) => wave.play);
    expect(find.byType(VoteSlip), findsNWidgets(5));
    expect(nudging(), isFalse);
    s
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    await _voteBegins(tester);
    await tester.pump(Motion.voteOpens + _ms * 20);
    await tester.pump();
    expect(find.byType(TalkScreen), findsNothing);
    expect(nudging(), isTrue);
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

  testWidgets('the board and the light are one thing through the change, '
      'and stay where they are', (tester) async {
    final s = await _atTalk(tester);
    Finder piece(Object name) => find.descendant(
      of: find.byWidgetPredicate((w) => w is Stays && w.name == name),
      matching: find.byWidgetPredicate(
        (w) => w is RepaintBoundary && w.key is GlobalKey,
      ),
    );
    final pieces = {
      for (final name in [
        ScreenPart.ground,
        (ScreenPart.board, #felt),
        (ScreenPart.board, #wood),
      ])
        name: tester.renderObject(piece(name)),
    };
    final at = tester.getRect(find.byType(BoardFrame).first);
    final sky = [
      for (var x = 0.0; x < 390; x += 13) (x, 4.0),
      for (var y = 0.0; y < 80; y += 9) (1.0, y),
    ];
    Future<List<int>> light() async {
      final frame = await FramePixels.of(tester);
      return [for (final (x, y) in sky) frame.at(x, y)];
    }

    final before = await light();
    s
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    await _voteBegins(tester);
    for (var i = 0; i < Motion.ballotOpens.inMilliseconds; i += 40) {
      for (final MapEntry(:key, :value) in pieces.entries) {
        expect(tester.renderObject(piece(key)), same(value), reason: '$key');
      }
      expect((await light()).take(30), before.take(30), reason: '$i ms');
      await tester.pump(_ms * 40);
    }
    await tester.pump();
    expect(find.byType(TalkScreen), findsNothing);
    expect(await light(), before);
    expect(tester.getRect(find.byType(BoardFrame)), at);
    await s.close(tester);
  });

  test('the talk folds and the vote stands as one wave from the bottom up, '
      'the names up within 0.9 s', () {
    const change = voteStands;
    final whole = change.length.inMilliseconds;
    expect(whole, lessThanOrEqualTo(900));
    final rows = [for (var i = 0; i < 10; i++) ScreenPart.row(i)];
    final going = change.runs(rows, leaving: true);
    final coming = change.runs(rows, leaving: false);
    for (var i = 0; i < rows.length; i++) {
      expect(coming[i]!.start, greaterThanOrEqualTo(going[i]!.end));
      expect(coming[i]!.end, lessThanOrEqualTo(1));
      if (i == 0) continue;
      expect(going[i]!.start, lessThan(going[i - 1]!.start));
      expect(coming[i]!.start, lessThan(coming[i - 1]!.start));
    }
  });

  for (final madeAhead in [false, true]) {
    group('what a finger holds as the vote comes'
        '${madeAhead ? ', made ahead' : ''}', () {
      /// The change to its end and on, [closed] in every frame of it, the
      /// finger down all the while; then lifted.
      Future<void> through(
        WidgetTester tester,
        ShellSetup s,
        TestGesture finger,
        void Function() closed, {
        int? liftAt,
      }) async {
        s
          ..answerMe(recordedMe('me_voting_unpicked'))
          ..resume();
        await _voteBegins(tester);
        expect(find.byType(TalkScreen), findsOneWidget, reason: 'going');
        for (var ms = 0; ms < 2400; ms += 16) {
          if (ms == liftAt) await finger.up();
          closed();
          await tester.pump(_ms * 16);
        }
        expect(find.byType(TalkScreen), findsNothing);
        if (liftAt == null) await finger.up();
        for (var i = 0; i < 20; i++) {
          await tester.pump(_ms * 20);
          closed();
        }
        expect(s.posts('/vote/'), 0);
        expect(s.posts('/ready/'), 0);
        expect(tester.takeException(), isNull);
      }

      testWidgets('My night open: closed from the first frame, and stays '
          'closed', (tester) async {
        final s = await _atTalk(tester, madeAhead: madeAhead);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(SealedNote)),
        );
        await tester.pump(_ms * 200);
        await tester.pump();
        expect(find.byType(MyNightPanel), findsOneWidget);
        await through(tester, s, finger, () {
          expect(find.byType(MyNightPanel), findsNothing);
          for (final rail in tester.widgetList<NightRail>(
            find.byType(NightRail),
          )) {
            expect(rail.you, isNull);
          }
        });
        await s.close(tester);
      });

      testWidgets('My night pressed, not yet open: never opens', (
        tester,
      ) async {
        final s = await _atTalk(tester, madeAhead: madeAhead);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(SealedNote)),
        );
        await tester.pump(_ms * 60);
        expect(find.byType(MyNightPanel), findsNothing);
        await through(
          tester,
          s,
          finger,
          () => expect(find.byType(MyNightPanel), findsNothing),
        );
        await s.close(tester);
      });

      for (final liftAt in [48, null]) {
        testWidgets('the button pressed as the talk goes, lifted '
            '${liftAt == null ? 'after' : 'in'} the change: neither screen acts '
            'on the lift, and the next press is the vote', (tester) async {
          final s = await _atTalk(tester, madeAhead: madeAhead);
          final finger = await tester.startGesture(
            tester.getCenter(
              find.descendant(
                of: find.byType(TalkScreen),
                matching: find.byType(PrimaryButton),
              ),
            ),
          );
          await tester.pump(_ms * 60);
          await through(tester, s, finger, () {}, liftAt: liftAt);
          final slip = find.byType(VoteSlip).first;
          s.answerPost('/vote/', 'game/vote_picked');
          await pressLikeAFinger(tester, slip);
          await tester.pump(_ms * 50);
          expect(s.posts('/vote/'), 1);
          expect(s.posts('/ready/'), 0);
          await s.close(tester);
        });
      }

      testWidgets('a card held: no role comes up over the vote', (
        tester,
      ) async {
        final s = await _atTalk(tester, madeAhead: madeAhead);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(DeckPile).first),
        );
        await tester.pump(_ms * 60);
        await through(
          tester,
          s,
          finger,
          () => expect(find.byType(RoleSheetBody), findsNothing),
        );
        await s.close(tester);
      });
    });
  }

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

  group('the vote\'s /me/ late: it opens at once', () {
    final voteFor = VoteCopy.voteFor.fill({'name': 'Ben'});
    final button = find.descendant(
      of: find.byType(VoteScreen),
      matching: find.byType(PrimaryButton),
    );
    PrimaryButton plaque(WidgetTester tester) => tester.widget(button);
    VoteSlip ben(WidgetTester tester) =>
        tester.widget(find.widgetWithText(VoteSlip, 'Ben'));

    /// Ben tapped, then "Vote for Ben", all before the `/me/`.
    Future<(ShellSetup, HeldReplies)> tapped(WidgetTester tester) async {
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
      expect(ben(tester).picked, isTrue);
      expect(plaque(tester).label, voteFor);
      final count = plaque(tester).detail;
      await pressLikeAFinger(tester, button);
      await tester.pump(_ms * 50);
      expect(plaque(tester).phase, ButtonPhase.locked, reason: 'not given');
      expect(plaque(tester).label, voteFor);
      expect(plaque(tester).detail, count);
      expect(ben(tester).sealed, isFalse);
      expect(s.posts('/vote/'), 0);
      return (s, held);
    }

    testWidgets('a slip tapped before it is the game\'s pick when it comes, '
        'and the vote is given and counted from then', (tester) async {
      final (s, held) = await tapped(tester);
      final before = plaque(tester).detail;
      held.releaseAll();
      await tester.pump();
      await tester.pump(_ms * 10);
      await tester.pump();
      expect(s.posts('/vote/'), 1);
      expect(s.lastBody('/vote/'), containsPair('lock', false));
      expect(ben(tester).picked, isTrue);
      expect(plaque(tester).phase, ButtonPhase.ready);
      await s.settle(tester);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, button);
      await tester.pump();
      expect(s.posts('/vote/'), 2);
      expect(s.lastBody('/vote/'), containsPair('lock', true));
      expect(ben(tester).sealed, isTrue);
      expect(plaque(tester).label, isNot(before), reason: 'counted at once');
      await s.settle(tester);
      await s.close(tester);
    });

    testWidgets('the results come first: no vote was shown as given, and none '
        'is sent', (tester) async {
      final (s, held) = await tapped(tester);
      s
        ..answerMe(recordedMe('me_results'))
        ..answerResults()
        ..resume();
      await tester.pump(_ms * 50);
      held.releaseAll();
      for (var i = 0; i < 60; i++) {
        await tester.pump(_ms * 50);
      }
      expect(find.byType(EndScreen), findsOneWidget);
      expect(find.byType(VoteScreen), findsNothing);
      expect(s.posts('/vote/'), 0);
      expect(tester.takeException(), isNull);
      await s.close(tester);
    });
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
    await tester.pump(Motion.ballotOpens * 0.9);
    await pressLikeAFinger(tester, voteRow('Ben'));
    await tester.pump();
    expect(s.posts('/vote/'), 1);
    await s.settle(tester);
    await s.close(tester);
  });
}
