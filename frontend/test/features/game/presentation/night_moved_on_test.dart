import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/sheet/became_samples.dart';
import '../../../helpers/shell_setup.dart';

// Friends read their result with the clock at 0 and did not see that the
// table was waiting for their touch. Once the server has moved on, and only
// then, the button says where the touch leads, and the banner is the running
// stage's: its title, its clock.

const _ms = Duration(milliseconds: 1);
const _elsewhere = Offset(10, 300);

Finder get _held => find.byType(HeldFace);
Finder get _button => find.descendant(
  of: find.byType(NightBoard),
  matching: find.byType(PrimaryButton),
);
PrimaryButton _shown(WidgetTester tester) => tester.widget(_button);

Finder get _banner => find.descendant(
  of: find.byType(NightBoard),
  matching: find.byType(ClockBanner),
);

/// The seconds the board shows; null: no number.
int? _seconds(WidgetTester tester) =>
    tester.widget<ClockBanner>(_banner).countdown?.secondsNow;

/// What must change together: the banner's title and number, the button.
typedef _Says = ({String title, int? seconds, String button});
_Says _says(WidgetTester tester) => (
  title: tester.widget<ClockBanner>(_banner).title,
  seconds: _seconds(tester),
  button: _shown(tester).label,
);

/// 4:52 left of the talk.
final _talkClock = DateTime.parse('2024-03-07T21:15:46Z');
const _Says _talkSays = (
  title: TalkCopy.headline,
  seconds: 292,
  button: NightCopy.joinTheTalk,
);

/// 5 s left of the Doppelganger's turn, 25 of the night's second one.
final _herClock = DateTime.parse('2024-03-07T21:24:43Z');
_Says _asleepSays({int? seconds = 25}) => (
  title: CommonCopy.nightTitle,
  seconds: seconds,
  button: NightCopy.backToSleep,
);

/// Pumps to [then]: each frame says all of it or none, and nothing shifts.
Future<void> _turnsAtOnce(WidgetTester tester, _Says then) async {
  final before = _says(tester);
  final places = [
    _banner,
    _button,
    find.text(NightCopy.you).first,
    if (_held.evaluate().isNotEmpty) _held,
  ];
  final rects = [for (final place in places) tester.getRect(place)];
  void look() {
    final now = _says(tester);
    if (now != then) {
      expect((now.title, now.seconds), (before.title, before.seconds));
      expect(now.button, isNot(then.button));
    }
    expect([for (final place in places) tester.getRect(place)], rects);
  }

  for (var i = 0; i < 60 && _says(tester) != then; i++) {
    await tester.pump(_ms * 5);
    look();
  }
  for (var i = 0; i < 30; i++) {
    expect(_says(tester), then);
    await tester.pump(fingerFrame);
    look();
  }
}

/// The Robber's swap pressed, its answer held.
Future<(ShellSetup, HeldReplies)> _chose(
  WidgetTester tester, {
  bool still = false,
  double textScale = 1,
  DateTime? clock,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_robber'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    textScale: textScale,
    clock: clock,
  );
  await s.settle(tester);
  s
    ..answerPost('/action/', 'game/choose_submitted_robber')
    ..answerPost('/night-results/seen/', 'game/night_results_seen')
    ..answerPost('/ready/', 'game/ready_talk');
  final answer = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/action/',
  );
  await pressLikeAFinger(tester, find.text('Ana').last);
  await tester.pump();
  await pressLikeAFinger(tester, _button);
  return (s, answer);
}

/// The server holds the choose and the turn goes on: others still choose.
Map<String, dynamic> _turnGoesOn() {
  final me = recordedMe('me_choose_prompt_robber')
    ..['night_results'] = recordedMe(
      'me_discussion_choose_robber',
    )['night_results'];
  (me['action_prompt'] as Map)
    ..['chosen'] = 1
    ..['chooses_left'] = 0;
  return me;
}

/// Her new card is up and the turn goes on.
Future<ShellSetup> _reading(
  WidgetTester tester, {
  bool still = false,
  double textScale = 1,
  DateTime? clock,
}) async {
  final (s, answer) = await _chose(
    tester,
    still: still,
    textScale: textScale,
    clock: clock,
  );
  s.answerMe(_turnGoesOn());
  answer.releaseAll();
  await s.settle(tester);
  await tester.pump(const Duration(seconds: 1));
  expect(_held, findsOneWidget);
  return s;
}

void _talkOpens(ShellSetup s) {
  final talk = recordedMe('me_discussion_choose_robber');
  s.answerMe(talk);
  s.ws
    ..addServerEvent(GameEvents.ownView(talk))
    ..addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
}

Future<void> _untilButton(WidgetTester tester, Words words) async {
  for (var i = 0; i < 60 && _shown(tester).label != words; i++) {
    await tester.pump(_ms * 5);
  }
  expect(_shown(tester).label, words);
}

/// The Doppelganger's own turn taken and the night's second turn open, her
/// two cards still up.
Future<ShellSetup> _asleepAgain(
  WidgetTester tester, {
  double textScale = 1,
  bool timed = true,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_doppelganger_followup'),
    learned: Cue.values.toSet(),
    clock: _herClock,
    textScale: textScale,
  );
  await s.settle(tester);
  s
    ..answerPost('/action/', 'game/choose_submitted_doppelganger_followup')
    ..answerPost('/night-results/seen/', 'game/night_results_seen');
  for (final card in [NightCopy.left, NightCopy.middle]) {
    await pressLikeAFinger(tester, find.text(card).last);
    await tester.pump();
  }
  await pressLikeAFinger(tester, _button);
  final asleep = herWindowTwo(RoleId.seer, HerTurn.acted);
  s.answerMe(asleep);
  s.ws.addServerEvent(
    ContractSamples.map('ws/game/night_window_2_doppelganger'),
  );
  if (timed) {
    s.ws.addServerEvent(GameEvents.ownView(asleep));
  } else {
    asleep.addAll({'deadline': null, 'stage_started_at': null});
    s.http.answer(
      'GET',
      '/onuw/games/${s.gameId}/me/',
      asleep,
      offContract: true, // the server times every night turn today
    );
  }
  await _turnsAtOnce(tester, _asleepSays(seconds: timed ? 25 : null));
  expect(_held, findsOneWidget);
  return s;
}

Future<void> _untilTalk(WidgetTester tester) async {
  for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(TalkScreen), findsOneWidget);
}

int _spoken(WidgetTester tester, String label) => find.semantics
    .byPredicate(
      (node) =>
          node.label == label &&
          node.getSemanticsData().hasAction(SemanticsAction.tap),
    )
    .evaluate()
    .length;

void main() {
  testWidgets('a clock at 0 changes nothing: the server moving on does', (
    tester,
  ) async {
    final zero = DateTime.parse(_turnGoesOn()['deadline'] as String);
    final s = await _reading(tester, clock: zero);
    await tester.pump(const Duration(seconds: 10));
    expect(_seconds(tester), 0);
    expect(_held, findsOneWidget);
    expect(_shown(tester).phase, ButtonPhase.done);
    expect(_shown(tester).label, NightCopy.chosen);

    _talkOpens(s);
    await _untilButton(tester, NightCopy.joinTheTalk);
    expect(_shown(tester).phase, ButtonPhase.ready);
    expect(_seconds(tester), 270);
    expect(_held, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a table that has moved on without this phone\'s own view of it '
      'says nothing yet', (tester) async {
    final s = await _reading(tester);
    s.failMe();
    s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
    await tester.pump(_ms * 100);
    await tester.pump(_ms * 100);
    expect(_held, findsOneWidget);
    expect(_shown(tester).label, NightCopy.chosen);
    s
      ..answerMe(recordedMe('me_discussion_choose_robber'))
      ..resume();
    await _untilButton(tester, NightCopy.joinTheTalk);
    await s.close(tester);
  });

  testWidgets('the Doppelganger is sent back to sleep, then, still reading, '
      'to the talk', (tester) async {
    final s = await _asleepAgain(tester);
    final talk = herTalk(RoleId.seer, HerTurn.acted);
    talk.addAll({
      'deadline': '2024-03-07T21:29:35Z',
      'stage_started_at': '2024-03-07T21:24:35Z',
    });
    s.answerMe(talk);
    s.ws
      ..addServerEvent(GameEvents.ownView(talk))
      ..addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
    await _turnsAtOnce(tester, _talkSays);
    expect(_held, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('"Back to sleep" leads to the night\'s second turn', (
    tester,
  ) async {
    final s = await _asleepAgain(tester);
    await tester.pump(Motion.footWakes);
    await pressLikeAFinger(tester, _button);
    await s.settle(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(_held, findsNothing);
    expect(_shown(tester).label, NightCopy.nothingToDo);
    expect(_seconds(tester), isNot(0));
    await s.close(tester);
  });

  testWidgets('"Back to sleep" stands only over a board that asks nothing, '
      '"Take my turn" only over one that asks, whatever she copied', (
    tester,
  ) async {
    final asks = <String, bool>{};
    for (final (name, role, next) in [
      for (final role in copiedNights.keys)
        (role.name, role, herWindowTwo(role, HerTurn.acted)),
      ('lone werewolf', RoleId.werewolf, herLoneWindowTwo()),
    ]) {
      await tester.pumpWidget(const SizedBox());
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_doppelganger_look'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      final looked = lookAnswered(role);
      s
        ..answerMe(looked)
        ..answerPost('/night-results/seen/', 'game/night_results_seen')
        ..http.answer('POST', '/onuw/games/${s.gameId}/action/', {
          ...ContractSamples.map(
            'http/game/choose_submitted_doppelganger_look',
          ),
          'night_results': [(looked['night_results'] as List).first],
        });
      await pressLikeAFinger(tester, find.text(copiedName(role)).last);
      await tester.pump();
      await pressLikeAFinger(tester, _button);
      await s.settle(tester);
      expect(_held, findsOneWidget, reason: name);
      s.answerMe(next);
      s.ws
        ..addServerEvent(
          ContractSamples.map('ws/game/night_window_2_doppelganger'),
        )
        ..addServerEvent(GameEvents.ownView(next));
      await s.settle(tester);
      await tester.pump(Motion.footWakes);
      expect(_held, findsOneWidget, reason: name);
      final says = _says(tester);

      await pressLikeAFinger(tester, _button);
      await s.settle(tester);
      expect(_held, findsNothing, reason: name);
      final board = tester.widget<NightBoard>(find.byType(NightBoard));
      expect(board.onward, isNull, reason: name);
      asks[name] = !board.prompt.sleeps;
      expect(
        says.button,
        board.prompt.sleeps ? NightCopy.backToSleep : NightCopy.takeMyTurn,
        reason: name,
      );
      expect(says.title, _says(tester).title, reason: name);
      expect(
        _shown(tester).label,
        board.prompt.sleeps ? NightCopy.nothingToDo : NightCopy.chooseNone,
        reason: name,
      );
      await s.close(tester);
    }
    expect(asks.values.toSet(), {true, false}, reason: '$asks');
  });

  for (final still in [false, true]) {
    final how = still ? ', reduce motion' : '';

    testWidgets('the button brings the talk, and is not its "Ready"$how', (
      tester,
    ) async {
      final s = await _reading(tester, still: still);
      _talkOpens(s);
      await _untilButton(tester, NightCopy.joinTheTalk);
      await tester.pump(Motion.footWakes);
      await pressLikeAFinger(tester, _button);
      await _untilTalk(tester);
      expect(_held, findsNothing);
      expect(s.posts('/ready/'), 0);
      await s.close(tester);
    });

    for (final after in [0, 100, 200]) {
      testWidgets('a double tap on Choose by the last to choose, its second '
          'tap $after ms after the card opened, leaves the card up$how', (
        tester,
      ) async {
        final (s, answer) = await _chose(tester, still: still);
        final at = tester.getCenter(_button);
        answer.releaseAll();
        _talkOpens(s);
        for (var i = 0; i < 20 && _held.evaluate().isEmpty; i++) {
          await tester.pump(_ms * 5);
        }
        expect(_held, findsOneWidget);
        await tester.pump(_ms * after);
        await pressAtLikeAFinger(tester, at);
        await tester.pump(const Duration(seconds: 1));
        expect(_held, findsOneWidget);
        expect(_shown(tester).label, NightCopy.joinTheTalk);
        await s.close(tester);
      });
    }

    testWidgets('nor does one whose answer comes before the table moves$how', (
      tester,
    ) async {
      final (s, answer) = await _chose(tester, still: still);
      final at = tester.getCenter(_button);
      s.answerMe(_turnGoesOn());
      answer.releaseAll();
      for (var i = 0; i < 20 && _held.evaluate().isEmpty; i++) {
        await tester.pump(_ms * 5);
      }
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 20);
      expect(_held, findsOneWidget);
      await s.close(tester);
    });

    testWidgets('a finger down on Choose before the button came does '
        'nothing$how', (tester) async {
      final (s, answer) = await _chose(tester, still: still);
      final finger = await tester.startGesture(tester.getCenter(_button));
      await tester.pump(fingerFrame);
      answer.releaseAll();
      _talkOpens(s);
      await _untilButton(tester, NightCopy.joinTheTalk);
      await tester.pump(Motion.footWakes);
      await finger.up();
      await tester.pump(_ms * 300);
      expect(_held, findsOneWidget);
      expect(find.byType(TalkScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('a touch elsewhere frees the page from the button\'s first '
        'frame$how', (tester) async {
      final s = await _reading(tester, still: still);
      _talkOpens(s);
      await _untilButton(tester, NightCopy.joinTheTalk);
      await pressAtLikeAFinger(tester, _elsewhere);
      await _untilTalk(tester);
      expect(_held, findsNothing);
      await s.close(tester);
    });
  }

  testWidgets('a finger still down after it put the card away: the button '
      'keeps its words and asks for nothing more', (tester) async {
    final s = await _reading(tester);
    _talkOpens(s);
    await _untilButton(tester, NightCopy.joinTheTalk);
    final finger = await tester.startGesture(_elsewhere);
    await tester.pump(_ms * 300);
    expect(_held, findsNothing);
    expect(_shown(tester).label, NightCopy.joinTheTalk);
    expect(isAction(_shown(tester)), isFalse);
    expect(find.byType(TalkScreen), findsNothing);
    await finger.up();
    await _untilTalk(tester);
    await s.close(tester);
  });

  for (final after in [0, 200, 450]) {
    testWidgets('an impatient second tap on Choose, long after the first, '
        'does not close the card a late answer opened $after ms before', (
      tester,
    ) async {
      final (s, answer) = await _chose(tester);
      final at = tester.getCenter(_button);
      s.answerMe(_turnGoesOn());
      await tester.pump(const Duration(seconds: 1));
      answer.releaseAll();
      for (var i = 0; i < 20 && _held.evaluate().isEmpty; i++) {
        await tester.pump(_ms * 5);
      }
      expect(_held, findsOneWidget);
      await tester.pump(_ms * after);
      await pressAtLikeAFinger(tester, at);
      await tester.pump(_ms * 300);
      expect(_held, findsOneWidget);
      await pressAtLikeAFinger(tester, _elsewhere);
      await tester.pump(_ms * 300);
      expect(_held, findsNothing, reason: 'any other place closes it');
      await s.close(tester);
    });
  }

  testWidgets('while the turn goes on the button\'s place puts the card away '
      'like any other', (tester) async {
    final s = await _reading(tester);
    await pressLikeAFinger(tester, _button);
    await tester.pump(_ms * 300);
    expect(_held, findsNothing);
    expect(find.byType(NightBoard), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('touched, the board leaves with its words and asks for nothing '
      'more', (tester) async {
    final s = await _reading(tester);
    _talkOpens(s);
    await _untilButton(tester, NightCopy.joinTheTalk);
    await tester.pump(Motion.footWakes);
    final place = tester.getRect(_button);
    await pressLikeAFinger(tester, _button);
    var leaving = 0;
    for (; _button.evaluate().isNotEmpty; leaving++) {
      expect(isAction(_shown(tester)), isFalse);
      expect(_shown(tester).label, NightCopy.joinTheTalk);
      expect(tester.getRect(_button).size, place.size);
      await tester.pump(fingerFrame);
    }
    expect(leaving, greaterThan(5), reason: 'the change was seen');
    await s.close(tester);
  });

  for (final size in const [Size(360, 640), Size(412, 915)]) {
    for (final scale in [1.0, 1.6]) {
      final at = '${size.width.round()} wide, text $scale';
      void sized(WidgetTester tester) {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
      }

      testWidgets('the talk\'s title, its number and the button come in one '
          'frame, and nothing shifts: $at', (tester) async {
        sized(tester);
        final s = await _reading(tester, textScale: scale, clock: _talkClock);
        expect(_says(tester).title, NightCopy.robberTitle);
        expect(_seconds(tester), 22);
        _talkOpens(s);
        await _turnsAtOnce(tester, _talkSays);
        await s.close(tester);
      });

      testWidgets('so do the second turn\'s, no 0 before them: $at', (
        tester,
      ) async {
        sized(tester);
        final s = await _asleepAgain(tester, textScale: scale);
        await s.close(tester);
      });
    }
  }

  testWidgets('an untimed second turn, an untimed talk: no number', (
    tester,
  ) async {
    final s = await _asleepAgain(tester, timed: false);
    final talk = herTalk(RoleId.seer, HerTurn.acted)
      ..addAll({'deadline': null, 'stage_started_at': null});
    s.answerMe(talk);
    s.ws
      ..addServerEvent(GameEvents.ownView(talk))
      ..addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
    await _turnsAtOnce(tester, (
      title: TalkCopy.headline,
      seconds: null,
      button: NightCopy.joinTheTalk,
    ));
    await s.close(tester);
  });

  testWidgets('one second turn, one number: a phone still reading, one that '
      'chooses, one with nothing to do; the first says no more than its own '
      'board does', (tester) async {
    final reading = await _asleepAgain(tester);
    final says = _says(tester);
    await reading.close(tester);
    for (final (phone, me, sleeps) in [
      ('her own board', herWindowTwo(RoleId.seer, HerTurn.acted), true),
      ('the Drunk', recordedMe('me_choose_prompt_drunk'), false),
      ('a Mason', recordedMe('me_choose_prompt_mason'), true),
    ]) {
      await tester.pumpWidget(const SizedBox());
      final s = await ShellSetup.pump(
        tester,
        me,
        learned: Cue.values.toSet(),
        clock: _herClock,
      );
      await s.settle(tester);
      expect(_seconds(tester), says.seconds, reason: phone);
      expect(_says(tester).title == says.title, sleeps, reason: phone);
      await s.close(tester);
    }
  });

  testWidgets('the talk\'s clock counts down over the card, and at 0 the card '
      'still waits', (tester) async {
    final s = await _reading(tester, clock: _talkClock);
    _talkOpens(s);
    await _turnsAtOnce(tester, _talkSays);
    Future<void> serverAt(Duration later) async {
      s.answerMe(
        recordedMe('me_discussion_choose_robber'),
        serverDate: _talkClock.add(later),
      );
      s.resume();
      await s.settle(tester);
    }

    await serverAt(const Duration(seconds: 10));
    expect(_seconds(tester), 282);
    await serverAt(const Duration(seconds: 292));
    expect(_says(tester), (
      title: TalkCopy.headline,
      seconds: 0,
      button: NightCopy.joinTheTalk,
    ));
    expect(_held, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a screen reader hears one way on, and it works', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await _reading(tester, clock: _talkClock);
    expect(_spoken(tester, RoleSheetCopy.close), 1);
    int titles(String title) => find.semantics.byLabel(title).evaluate().length;
    _talkOpens(s);
    await _untilButton(tester, NightCopy.joinTheTalk);
    expect(_spoken(tester, RoleSheetCopy.close), 0);
    expect(_spoken(tester, NightCopy.joinTheTalk), 1);
    expect(titles(NightCopy.robberTitle), 0);
    expect(titles(TalkCopy.headline), 1);
    final title = find.semantics.byLabel(TalkCopy.headline).evaluate().single;
    s.slept = const Duration(seconds: 1);
    await tester.pump(const Duration(seconds: 1));
    expect(find.semantics.byLabel('4:51'), findsOne);
    expect(
      find.semantics.byLabel(TalkCopy.headline).evaluate().single.id,
      title.id,
      reason: 'a second going by leaves the title alone',
    );
    tester.semantics.tap(find.semantics.byLabel(NightCopy.joinTheTalk));
    await _untilTalk(tester);
    expect(_held, findsNothing);
    await s.close(tester);
    semantics.dispose();
  });

  testWidgets('the vote takes the friend who still reads', (tester) async {
    final s = await _reading(tester);
    _talkOpens(s);
    await _untilButton(tester, NightCopy.joinTheTalk);
    final night = recordedMe('me_choose_prompt_robber');
    final vote = {
      ...recordedMe('me_voting_unpicked'),
      'game_id': night['game_id'],
      'player_id': night['player_id'],
    };
    s.answerMe(vote);
    s.ws
      ..addServerEvent(GameEvents.ownView(vote))
      ..addServerEvent(GameEvents.phaseChange(phase: 'voting'));
    await s.settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(_held, findsNothing);
    expect(find.byType(NightBoard), findsNothing);
    expect(find.byType(TalkScreen), findsNothing);
    await s.close(tester);
  });
}
