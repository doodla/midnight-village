// 04, 06, 08 and 09: a phone never looks ready, voted or chosen until the
// server has the tap (first-time play spec, rule 8). On its way the button
// stays down under its own words; lost it says "Try again" over what it
// sends (06, 09) or the count (04, 08); the tick, the red target, the count
// and this player's own hourglass wait for the answer.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/said.dart';
import '../../../helpers/shell_setup.dart';

final _button = find.byType(PrimaryButton);
PrimaryButton _plaque(WidgetTester tester) =>
    tester.widget<PrimaryButton>(_button.last);

/// How far down the button stands.
double _down(WidgetTester tester) => tester
    .widget<PressLayer>(
      find.descendant(of: _button.last, matching: find.byType(PressLayer)),
    )
    .press
    .value;

/// The thickness of the main button's paper, which it sinks by.
const _edge = 5.0;

bool _says(String words) => find
    .descendant(of: _button.last, matching: find.text(words))
    .evaluate()
    .isNotEmpty;

/// One screen's own tap: from [me], [reach] brings its button to [words], and
/// [answer] is what the server says when it takes it.
class _Screen {
  const _Screen({
    required this.name,
    required this.me,
    required this.reach,
    required this.path,
    required this.answer,
    required this.words,
    required this.spoken,
    required this.under,
    required this.next,
    required this.nextScreen,
    required this.event,
    this.after,
  });

  final String name;
  final String me;
  final Future<void> Function(WidgetTester tester) reach;
  final String path;
  final String answer;
  final String words;
  final String spoken;

  /// The line under "Try again".
  final String under;

  /// `/me/` once the stage has ended without the tap.
  final String next;
  final AppScreen nextScreen;
  final String event;

  /// `/me/` once the server holds the tap.
  final String? after;

  @override
  String toString() => name;
}

Future<void> _seen(WidgetTester tester) async {
  final gesture = await holdDown(tester, find.byType(FaceDownCard));
  await gesture.up();
  await tester.pump();
  await tester.pump(HoldToReveal.flip);
  await tester.pump(HoldToReveal.flip);
}

Future<void> _pickCleo(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.text('Cleo').last);
  await tester.pump(Motion.settle);
  await tester.pump(Motion.settle);
}

const _screens = [
  _Screen(
    name: '04',
    me: 'me_look_stage',
    reach: _seen,
    path: '/ready/',
    answer: 'game/ready_look',
    words: 'Ready',
    spoken: 'Try again, ready',
    under: '0 of 5 ready',
    next: 'me_choose_prompt_seer',
    nextScreen: AppScreen.nightBoard,
    event: 'night_window_2',
    after: 'me_look_ready',
  ),
  _Screen(
    name: '06',
    me: 'me_choose_prompt_seer',
    reach: _pickCleo,
    path: '/action/',
    answer: 'game/choose_submitted_seer',
    words: 'See Cleo',
    spoken: 'Try again, see Cleo',
    under: 'See Cleo',
    next: 'me_discussion_choose_seer',
    nextScreen: AppScreen.talk,
    event: 'phase_change_discussion',
  ),
  _Screen(
    name: '08',
    me: 'me_discussion_choose_seer',
    reach: _nothing,
    path: '/ready/',
    answer: 'game/ready_talk',
    words: 'Ready to vote',
    spoken: 'Try again, ready to vote',
    under: '0 of 5 ready',
    next: 'me_voting_unpicked',
    nextScreen: AppScreen.vote,
    event: 'phase_change_voting',
    after: 'me_talk_ready',
  ),
  _Screen(
    name: '09',
    me: 'me_voting_picked',
    reach: _nothing,
    path: '/vote/',
    answer: 'game/vote_locked',
    words: 'Vote for Cleo',
    spoken: 'Try again, vote for Cleo',
    under: 'Vote for Cleo',
    next: 'me_results',
    nextScreen: AppScreen.end,
    event: 'game_results',
    after: 'me_voting_locked',
  ),
];

Future<void> _nothing(WidgetTester tester) async {}

/// Everything on the screen that says the tap is done.
List<String> _doneSigns(WidgetTester tester) => [
  if (_plaque(tester).phase case ButtonPhase.done || ButtonPhase.on)
    'the tick: ${_plaque(tester).label}',
  for (final row in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
    if (row.sealed) 'the seal on ${row.name}',
  for (final tag in tester.widgetList<NameTag>(find.byType(NameTag)))
    if (tag.name == 'Ana' && tag.state != TagState.pending) "Ana's own tag",
  for (final text in tester.widgetList<Text>(find.byType(Text)))
    if (text.data case final said?)
      if (RegExp(r'^1 of 5 ').hasMatch(said) || said == NightCopy.chosen) said,
];

/// Ana's own hourglass, where the screen has her tag.
bool _waitedFor(WidgetTester tester) => tester
    .widgetList<NameTag>(find.byType(NameTag))
    .any((t) => t.name == 'Ana' && t.state == TagState.pending);

Future<ShellSetup> _open(
  WidgetTester tester,
  _Screen screen, {
  bool still = false,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(screen.me),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  await screen.reach(tester);
  expect(_says(screen.words), isTrue, reason: 'before the tap');
  return s;
}

HeldReplies _holdAnswers(ShellSetup s, _Screen screen) =>
    s.http.hold(method: 'POST', path: '/onuw/games/${s.gameId}${screen.path}');

void _stopHolding(ShellSetup s, _Screen screen) => s.http.stopHolding(
  method: 'POST',
  path: '/onuw/games/${s.gameId}${screen.path}',
);

/// The tap on its way: down, its own words, nothing done.
void _expectHeld(WidgetTester tester, _Screen screen) {
  expect(_down(tester), 1, reason: 'down');
  expect(_says(screen.words), isTrue, reason: 'its own words');
  expect(_says(BannerCopy.tryAgain), isFalse);
  expect(_doneSigns(tester), isEmpty);
}

void _expectLost(WidgetTester tester, _Screen screen) {
  expect(_down(tester), closeTo(0, 0.001), reason: 'up');
  expect(_says(BannerCopy.tryAgain), isTrue);
  expect(_says(screen.under), isTrue, reason: 'under it: ${screen.under}');
  expect(said(BannerCopy.notSent), findsNothing, reason: 'no lantern');
  expect(find.bySemanticsLabel(screen.spoken), findsOneWidget);
  expect(_doneSigns(tester), isEmpty);
}

/// The button's box on the screen, wherever its paper is drawn.
Rect _box(WidgetTester tester) => tester.getRect(_button.last);

/// How far the button's words are drawn under where they rest.
double _sunk(WidgetTester tester, String words, double rest) =>
    tester
        .getTopLeft(
          find.descendant(of: _button.last, matching: find.text(words)),
        )
        .dy -
    rest;

void _expectDone(WidgetTester tester) {
  expect(_plaque(tester).phase, isIn([ButtonPhase.done, ButtonPhase.on]));
  expect(_doneSigns(tester), isNotEmpty);
  expect(_waitedFor(tester), isFalse);
  expect(find.text(BannerCopy.tryAgain), findsNothing);
}

/// [screen]'s tap is answered with the recorded [answer], [values] changed.
void _answerWith(
  ShellSetup s,
  _Screen screen,
  String answer,
  Map<String, dynamic> values,
) => s.http.answer(
  'POST',
  '/onuw/games/${s.gameId}${screen.path}',
  withValues(ContractSamples.map('http/game/$answer'), values),
);

/// The answer in, and the first frame drawn with it.
Future<void> _nextFrame(WidgetTester tester) async {
  await tester.pump(fingerFrame);
  await tester.pump();
}

void main() {
  for (final screen in _screens) {
    group('$screen', () {
      testWidgets('a tap: the button stays down under its own words, nothing '
          'running, until the answer; then it is done at once', (tester) async {
        final s = await _open(tester, screen);
        final waited = _waitedFor(tester);
        final running = tester.binding.transientCallbackCount;
        final box = _box(tester);
        final words = tester
            .getTopLeft(
              find.descendant(
                of: _button.last,
                matching: find.text(screen.words),
              ),
            )
            .dy;
        final answers = _holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, _button.last);
        for (var i = 0; i < 60; i++) {
          _expectHeld(tester, screen);
          expect(_waitedFor(tester), waited, reason: 'the own hourglass');
          if (i > 6) {
            expect(
              tester.binding.transientCallbackCount,
              lessThanOrEqualTo(running),
              reason: 'nothing runs while it waits',
            );
          }
          await tester.pump(fingerFrame);
        }
        expect(tester.getSemantics(_button.last).value, SpokenCopy.working);
        final sunk = _sunk(tester, screen.words, words);
        expect(sunk, closeTo(_edge, 0.01), reason: 'by its own edge');
        for (final tag in find.byType(NameTag).evaluate()) {
          final its = tester.getRect(find.byWidget(tag.widget));
          expect(
            its.overlaps(box.shift(Offset(0, sunk))),
            isFalse,
            reason: 'over ${(tag.widget as NameTag).name}',
          );
        }

        answers.releaseAll();
        await _nextFrame(tester);
        _expectDone(tester);
        await s.settle(tester);
        await tester.pump(Motion.quick);
        expect(_down(tester), closeTo(0, 0.001));
        expect(_box(tester), box, reason: 'the button has not moved');
        expect(s.posts(screen.path), 1);
        await s.close(tester);
      });

      testWidgets('a second tap while it is down does nothing: one request', (
        tester,
      ) async {
        final s = await _open(tester, screen);
        final answers = _holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, _button.last);
        await pressLikeAFinger(tester, _button.last);
        await pressLikeAFinger(tester, _button.last);
        _expectHeld(tester, screen);
        answers.releaseAll();
        await s.settle(tester);
        expect(s.posts(screen.path), 1);
        _expectDone(tester);
        await s.close(tester);
      });

      testWidgets('lost: it comes up and says "Try again", and stays so while '
          'it is sent again by itself; it lands with no second tap', (
        tester,
      ) async {
        final s = await _open(tester, screen);
        final box = _box(tester);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, _button.last);
        await s.settle(tester);
        _expectLost(tester, screen);
        expect(_box(tester), box, reason: 'the button has not moved');

        // The line comes back: it goes again, and is lost again.
        s.socket(connected: false);
        await tester.pump();
        s.socket(connected: true);
        for (var i = 0; i < 30; i++) {
          await tester.pump(fingerFrame);
          _expectLost(tester, screen);
        }

        s.answerPost(screen.path, screen.answer);
        await tester.pump(testHealTiming.maxRetry * 2);
        await s.settle(tester);
        _expectDone(tester);
        await s.close(tester);
      });

      testWidgets('lost, then "Try again": down under those words, sent at '
          'once, the same request', (tester) async {
        final s = await _open(tester, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, _button.last);
        await s.settle(tester);
        _expectLost(tester, screen);
        final body = s.lastBody(screen.path);

        final answers = _holdAnswers(s, screen);
        await tester.pump(testHealTiming.maxRetry);
        s.answerPost(screen.path, screen.answer);
        final sent = s.posts(screen.path);
        await pressLikeAFinger(tester, _button.last);
        expect(s.posts(screen.path), sent + 1, reason: 'at once');
        expect(s.lastBody(screen.path), body);
        for (var i = 0; i < 20; i++) {
          await tester.pump(fingerFrame);
          expect(_down(tester), 1);
          expect(_says(BannerCopy.tryAgain), isTrue);
          expect(_doneSigns(tester), isEmpty);
        }
        await pressLikeAFinger(tester, _button.last);
        expect(s.posts(screen.path), sent + 1, reason: 'one request');
        answers.releaseAll();
        _stopHolding(s, screen);
        await s.settle(tester);
        _expectDone(tester);
        await s.close(tester);
      });

      testWidgets('lost, "Try again", lost again: up once more', (
        tester,
      ) async {
        final s = await _open(tester, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, _button.last);
        await s.settle(tester);
        await pressLikeAFinger(tester, _button.last);
        await s.settle(tester);
        _expectLost(tester, screen);
        await s.close(tester);
      });

      testWidgets('the stage ends while the button is down: the next screen, '
          'and no word of the tap', (tester) async {
        final s = await _open(tester, screen);
        final answers = _holdAnswers(s, screen);
        s.failPost(screen.path);
        await pressLikeAFinger(tester, _button.last);
        await tester.pump(Motion.press);
        _expectHeld(tester, screen);

        s.answerMe(recordedMe(screen.next));
        if (screen.nextScreen == AppScreen.end) s.answerResults();
        s.ws.addServerEvent(ContractSamples.map('ws/game/${screen.event}'));
        await s.settle(tester);
        answers.releaseAll();
        await s.settle(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(s.screenOn(tester), screen.nextScreen);
        expect(find.text(BannerCopy.tryAgain), findsNothing);
        expect(said(BannerCopy.notSent), findsNothing);
        expect(tester.takeException(), isNull);
        await s.close(tester);
      });

      testWidgets('the line drops with the tap unsent: nothing says done, and '
          'back on the line it lands with no second tap', (tester) async {
        final s = await _open(tester, screen);
        s
          ..failPost(screen.path)
          ..failMe()
          ..socket(connected: false);
        await tester.pump();
        await pressLikeAFinger(tester, _button.last);
        for (var i = 0; i < 40; i++) {
          await tester.pump(fingerFrame);
          expect(_doneSigns(tester), isEmpty);
        }
        await s.settle(tester);
        _expectLost(tester, screen);

        s
          ..answerPost(screen.path, screen.answer)
          ..answerMe(recordedMe(screen.after ?? screen.me))
          ..socket(connected: true);
        await tester.pump(testHealTiming.maxRetry * 2);
        await s.settle(tester);
        expect(find.text(BannerCopy.tryAgain), findsNothing);
        await s.close(tester);
      });

      testWidgets('reduced motion: down and up with nothing moving between', (
        tester,
      ) async {
        final s = await _open(tester, screen, still: true);
        final answers = _holdAnswers(s, screen);
        s.answerPost(screen.path, screen.answer);
        await pressLikeAFinger(tester, _button.last);
        final seen = <double>{};
        for (var i = 0; i < 20; i++) {
          seen.add(_down(tester));
          await tester.pump(fingerFrame);
        }
        expect(seen, {1.0});
        answers.releaseAll();
        await _nextFrame(tester);
        _expectDone(tester);
        expect(_down(tester), 0);
        await s.close(tester);
      });
    });
  }

  testWidgets('on every screen, in every frame from the tap to the answer '
      '(on its way, lost, going again, tried again), nothing says it is '
      'done', (tester) async {
    for (final screen in _screens) {
      final s = await _open(tester, screen);
      Future<void> frames(int count, String step) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(fingerFrame);
          expect(_doneSigns(tester), isEmpty, reason: '$screen, $step');
        }
      }

      final answers = _holdAnswers(s, screen);
      s.failPost(screen.path);
      await pressLikeAFinger(tester, _button.last);
      await frames(10, 'on its way');
      answers.releaseAll();
      _stopHolding(s, screen);
      await frames(40, 'lost');
      final again = _holdAnswers(s, screen);
      await frames(10, 'going again by itself');
      await pressLikeAFinger(tester, _button.last);
      await frames(10, 'tried again');
      s.answerPost(screen.path, screen.answer);
      again.releaseAll();
      _stopHolding(s, screen);
      await s.settle(tester);
      _expectDone(tester);
      await s.close(tester);
    }
  });

  group('08, ready taken back', () {
    final screen = _screens[2];

    Future<ShellSetup> ready(WidgetTester tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        learned: Cue.values.toSet(),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      expect(_plaque(tester).phase, ButtonPhase.on);
      return s;
    }

    final tick = find.descendant(
      of: _button.last,
      matching: find.byType(PaperMark),
    );

    /// On its cream paper with the true count, and its tick unless [lost].
    void stillReady(WidgetTester tester, {bool lost = false}) {
      expect(_plaque(tester).phase, ButtonPhase.on);
      expect(_says('1 of 5 ready'), isTrue);
      expect(_waitedFor(tester), isFalse);
      expect(_says(BannerCopy.tryAgain), lost);
      expect(tick, lost ? findsNothing : findsOneWidget);
    }

    void answerOff(ShellSetup s) => _answerWith(s, screen, 'ready_talk_off', {
      // The recorded one is another player's.
      'progress': recordedMe(screen.me)['progress'],
    });

    testWidgets('it still says ready, held down, until the server has it', (
      tester,
    ) async {
      final s = await ready(tester);
      final rest = tester.getTopLeft(find.text('1 of 5 ready')).dy;
      final answers = _holdAnswers(s, screen);
      answerOff(s);
      await pressLikeAFinger(tester, _button.last);
      for (var i = 0; i < 30; i++) {
        stillReady(tester);
        expect(_down(tester), 1);
        await tester.pump(fingerFrame);
      }
      expect(
        _sunk(tester, '1 of 5 ready', rest),
        closeTo(_edge, 0.01),
        reason: 'as far as the gold one',
      );
      await pressLikeAFinger(tester, _button.last);
      expect(s.posts('/ready/'), 1);
      answers.releaseAll();
      await _nextFrame(tester);
      expect(_plaque(tester).phase, ButtonPhase.ready);
      expect(_says('Ready to vote'), isTrue);
      expect(_waitedFor(tester), isTrue);
      await s.settle(tester);
      expect((s.lastBody('/ready/') as Map)['ready'], isFalse);
      await s.close(tester);
    });

    testWidgets('lost, it is up on its cream paper, "Try again" over the true '
        'count, no tick, as tall as before; a tap sends the same again', (
      tester,
    ) async {
      final s = await ready(tester);
      final box = _box(tester);
      s.failPost('/ready/');
      await pressLikeAFinger(tester, _button.last);
      await s.settle(tester);
      stillReady(tester, lost: true);
      expect(_box(tester), box);
      expect(find.bySemanticsLabel('Try again, 1 of 5 ready'), findsOne);
      expect(_down(tester), closeTo(0, 0.001));
      expect(said(BannerCopy.notSent), findsNothing);
      final body = s.lastBody('/ready/');
      final answers = _holdAnswers(s, screen);
      await tester.pump(testHealTiming.maxRetry);
      answerOff(s);
      await pressLikeAFinger(tester, _button.last);
      expect(_down(tester), 1);
      stillReady(tester, lost: true);
      expect(s.lastBody('/ready/'), body);
      answers.releaseAll();
      _stopHolding(s, screen);
      await s.settle(tester);
      expect(_says('Ready to vote'), isTrue);
      await s.close(tester);
    });

    testWidgets('lost, sent again by itself and lost again: "Try again" in '
        'every frame, until it lands with no second tap', (tester) async {
      final s = await ready(tester);
      s.failPost('/ready/');
      await pressLikeAFinger(tester, _button.last);
      await s.settle(tester);
      s.socket(connected: false);
      await tester.pump();
      s.socket(connected: true);
      for (var i = 0; i < 30; i++) {
        await tester.pump(fingerFrame);
        stillReady(tester, lost: true);
      }
      answerOff(s);
      await tester.pump(testHealTiming.maxRetry * 2);
      await s.settle(tester);
      expect(_says('Ready to vote'), isTrue);
      expect(find.text(BannerCopy.tryAgain), findsNothing);
      await s.close(tester);
    });
  });

  group('08, a finger on "Try again" as the phone\'s own sending lands under '
      'it: the tap means what it meant when the finger came down', () {
    final screen = _screens[2];

    for (final back in [false, true]) {
      testWidgets(back ? 'ready taken back' : 'ready', (tester) async {
        final s = await ShellSetup.pump(
          tester,
          recordedMe(back ? 'me_talk_ready' : screen.me),
          learned: Cue.values.toSet(),
          before: (s) => s.answerNightResultsSeen(),
        );
        await s.settle(tester);
        s.failPost('/ready/');
        await pressLikeAFinger(tester, _button.last);
        await s.settle(tester);
        expect(_says(BannerCopy.tryAgain), isTrue);
        final body = s.lastBody('/ready/') as Map;
        expect(body['ready'], !back);

        if (back) {
          _answerWith(s, screen, 'ready_talk_off', {
            'progress': recordedMe(screen.me)['progress'],
          });
        } else {
          s.answerPost('/ready/', 'game/ready_talk');
        }
        final finger = await tester.startGesture(tester.getCenter(_button));
        await tester.pump(testHealTiming.maxRetry * 2);
        await s.settle(tester);
        final landed = back ? ButtonPhase.ready : ButtonPhase.on;
        expect(_plaque(tester).phase, landed, reason: 'landed under it');
        final sent = s.posts('/ready/');
        await finger.up();
        await s.settle(tester);
        expect(s.posts('/ready/'), sent, reason: 'the lift sends nothing');
        expect(s.lastBody('/ready/'), body);
        expect(_plaque(tester).phase, landed);
        expect(_down(tester), closeTo(0, 0.001));

        // The next tap is a new one.
        await pressLikeAFinger(tester, _button.last);
        expect((s.lastBody('/ready/') as Map)['ready'], back);
        await s.settle(tester);
        await s.close(tester);
      });
    }
  });

  group('09, the names', () {
    final screen = _screens[3];
    VoteSlip row(WidgetTester tester, String name) =>
        tester.widget<VoteSlip>(find.widgetWithText(VoteSlip, name));

    testWidgets('the chosen name stays lifted and is no red target, sending '
        'and lost', (tester) async {
      final s = await _open(tester, screen);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, _button.last);
      for (var i = 0; i < 40; i++) {
        expect(row(tester, 'Cleo').picked, isTrue);
        expect(row(tester, 'Cleo').sealed, isFalse);
        await tester.pump(fingerFrame);
      }
      _expectLost(tester, screen);
      await s.close(tester);
    });

    testWidgets('while the vote is on its way a name takes no tap', (
      tester,
    ) async {
      final s = await _open(tester, screen);
      final answers = _holdAnswers(s, screen);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, _button.last);
      await pressLikeAFinger(tester, voteRow('Ben'));
      _expectHeld(tester, screen);
      expect(row(tester, 'Ben').picked, isFalse);
      answers.releaseAll();
      await s.settle(tester);
      expect(s.posts('/vote/'), 1);
      expect(row(tester, 'Cleo').sealed, isTrue);
      await s.close(tester);
    });

    testWidgets('lost, another name can be picked and voted for in its place; '
        'back on the first it is "Try again"', (tester) async {
      final s = await _open(tester, screen);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, _button.last);
      await s.settle(tester);
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(Motion.settle);
      expect(_says('Vote for Ben'), isTrue);
      await pressLikeAFinger(tester, voteRow('Cleo'));
      await tester.pump(Motion.settle);
      _expectLost(tester, screen);
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(Motion.settle);
      final answers = _holdAnswers(s, screen);
      await tester.pump(testHealTiming.maxRetry);
      _answerWith(s, screen, 'vote_locked', {'target_player_id': 28});
      await pressLikeAFinger(tester, _button.last);
      expect((s.lastBody('/vote/') as Map)['target_player_id'], 28);
      expect(_says('Vote for Ben'), isTrue);
      expect(_down(tester), 1);
      expect(_doneSigns(tester), isEmpty);
      answers.releaseAll();
      _stopHolding(s, screen);
      await s.settle(tester);
      expect(row(tester, 'Ben').sealed, isTrue);
      await s.close(tester);
    });

    testWidgets('a change of vote: the seal stays on the name the server has; '
        'lost, a tap on that name gives it again', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_locked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, voteRow('Ben'));
      await tester.pump(Motion.settle);
      expect(_says('Change to Ben'), isTrue);
      await pressLikeAFinger(tester, _button.last);
      for (var i = 0; i < 40; i++) {
        expect(row(tester, 'Cleo').sealed, isTrue);
        expect(row(tester, 'Ben').sealed, isFalse);
        expect(row(tester, 'Ben').picked, isTrue);
        expect(_plaque(tester).phase, ButtonPhase.ready);
        await tester.pump(fingerFrame);
      }
      expect(_says(BannerCopy.tryAgain), isTrue);
      expect(find.bySemanticsLabel('Try again, change to Ben'), findsOne);

      final answers = _holdAnswers(s, screen);
      await tester.pump(testHealTiming.maxRetry);
      s.answerPost('/vote/', 'game/vote_locked');
      await pressLikeAFinger(tester, voteRow('Cleo'));
      expect((s.lastBody('/vote/') as Map)['target_player_id'], 29);
      expect(_plaque(tester).phase, ButtonPhase.done);
      expect(row(tester, 'Cleo').sealed, isTrue);
      answers.releaseAll();
      _stopHolding(s, screen);
      await s.settle(tester);
      expect(row(tester, 'Cleo').sealed, isTrue);
      expect(_plaque(tester).phase, ButtonPhase.done);
      await s.close(tester);
    });

    testWidgets('a lost pick (no vote yet) keeps its lantern until it lands, '
        'through its own sendings', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_unpicked'),
        learned: Cue.values.toSet(),
      );
      await s.settle(tester);
      s.failPost('/vote/');
      await pressLikeAFinger(tester, voteRow('Cleo'));
      await s.settle(tester);
      s.socket(connected: false);
      await tester.pump();
      s.socket(connected: true);
      for (var i = 0; i < 30; i++) {
        await tester.pump(fingerFrame);
        expect(said(BannerCopy.notSent), findsOneWidget);
        expect(_says('Vote for Cleo'), isTrue);
      }
      s.answerPost('/vote/', 'game/vote_repicked');
      await tester.pump(testHealTiming.maxRetry * 2);
      await s.settle(tester);
      expect(said(BannerCopy.notSent), findsNothing);
      await s.close(tester);
    });
  });
}
