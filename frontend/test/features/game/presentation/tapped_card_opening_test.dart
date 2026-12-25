import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/foot_guard.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/shell_picks.dart';
import '../../../helpers/shell_setup.dart';

// A turn opens under a finger that was doing something else: holding the own
// card on 04, or tapping cards idly as others took their turn. A card it
// would tick is not ticked, and nothing of it reaches the server.

const _ms = Duration(milliseconds: 1);

Map<String, dynamic> get _turn => recordedMe('me_choose_prompt_robber');

Map<String, dynamic> _before(String sample, {List<String> also = const []}) {
  final me = recordedMe(sample);
  return withValues(_turn, {
    for (final key in [
      'stage',
      'action_prompt',
      'current_wave',
      'progress',
      ...also,
    ])
      key: me[key],
  });
}

/// What the Robber's phone shows as the turn opens.
enum _From {
  yourCard('from "Your card"'),
  firstTurn('at the second turn');

  const _From(this.words);

  final String words;

  Map<String, dynamic> get me => switch (this) {
    yourCard => _before('me_look_stage', also: ['ready', 'night_results']),
    firstTurn => _before('me_choose_prompt_window1_sleeper'),
  };
}

Future<ShellSetup> _on(WidgetTester tester, _From from) async {
  final me = from.me;
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    before: (s) {
      SharedPreferences.setMockInitialValues({
        '${YourCardScreen.lookedPrefix}${me['player_id']}.${me['stage']}': '1',
      });
      takesPicks(s, _turn);
      s.answerMe(me);
    },
  );
  await s.settle(tester);
  return s;
}

bool get _there => find
    .byWidgetPredicate(
      (w) => w is NightBoard && w.prompt.stage == _turn['stage'],
    )
    .evaluate()
    .isNotEmpty;

/// The turn opens; returns in the first frame that has shown it. [slow]: how
/// long the phone draws at each frame until then.
Future<void> _opens(
  WidgetTester tester,
  ShellSetup s, {
  Duration slow = Duration.zero,
}) async {
  s
    ..answerMe(_turn)
    ..resume();
  Future<void> frame(Duration time, {bool shows = true}) async {
    void draws(Duration _) {
      if (_there && shows) {
        (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
          slow,
        );
      }
    }

    final phone = SchedulerBinding.instance;
    // Before whatever the frame itself asks to hear at its end.
    _there
        ? phone.scheduleFrameCallback(draws)
        : phone.addPostFrameCallback(draws);
    await tester.pump(time);
  }

  for (var i = 0; i < 400 && !_there; i++) {
    await frame(_ms * 5);
  }
  expect(_there, isTrue);
  // In motion the first frame still shows the last screen alone.
  await frame(_ms, shows: find.byType(YourCardScreen).evaluate().isNotEmpty);
}

/// The app runs in a browser, which has told of its pictures before or not.
void _browser({required bool told}) {
  FootGuard.drawsBehind = true;
  FootGuard.tells = told;
  addTearDown(() => FootGuard.drawsBehind = FootGuard.tells = false);
}

/// It tells that the newest picture is on the glass now.
void _tells(WidgetTester tester) {
  final phone = tester.binding.platformDispatcher;
  phone.onReportTimings!([
    FrameTiming(
      vsyncStart: 0,
      buildStart: 0,
      buildFinish: 0,
      rasterStart: 0,
      rasterFinish: 0,
      rasterFinishWallTime: 0,
      frameNumber: phone.frameData.frameNumber,
    ),
  ]);
}

Finder _card(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(FaceDownCard));
final _own = find.byKey(OwnNightCard.boardKey);

List<String?> _lifted(WidgetTester tester) => [
  for (final card in tester.widgetList<FaceDownCard>(find.byType(FaceDownCard)))
    if (card.selected) card.semanticLabel,
];

List<Object?> _sent(ShellSetup s) => [
  for (final post in s.http.picks) (post.data as Map)['picks'],
];

void _nothing(WidgetTester tester, ShellSetup s, String when) {
  expect(_lifted(tester), isEmpty, reason: when);
  expect(_sent(s), isEmpty, reason: when);
}

/// A finger at [at] for [time], a frame at a time.
Future<void> _press(WidgetTester tester, Offset at, Duration time) async {
  final finger = await tester.createGesture();
  Duration now() =>
      Duration(microseconds: tester.binding.clock.now().microsecondsSinceEpoch);
  await finger.down(at, timeStamp: now());
  await _frames(tester, time);
  await finger.up(timeStamp: now());
  await tester.pump();
}

Future<void> _frames(WidgetTester tester, Duration time) async {
  for (var t = Duration.zero; t < time; t += fingerFrame) {
    tester.binding.scheduleFrame();
    await tester.pump(fingerFrame);
  }
}

const _tap = Duration(milliseconds: 80);
const _long = Duration(milliseconds: 400);

void main() {
  for (final size in const [Size(360, 640), Size(390, 844), Size(411, 915)]) {
    for (final time in const [_tap, _long]) {
      testWidgets('the own card pressed again on 04 as the night opens, '
          '${time.inMilliseconds} ms, at ${size.width}: no card there is '
          'ticked', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = await _on(tester, _From.yourCard);
        final own = tester.getRect(find.byType(FaceDownCard).first);
        await _opens(tester, s);
        await tester.pump(_ms * 50);
        final under = [
          for (final name in ['Ana', 'Cleo'])
            if (own.contains(tester.getCenter(_card(name))))
              tester.getCenter(_card(name)),
        ];
        expect(under, isNotEmpty, reason: 'a seat lies where the card lay');
        await _press(tester, under.first, time);
        await s.settle(tester);
        _nothing(tester, s, 'pressed at ${under.first}');
        await s.close(tester);
      });
    }
  }

  for (final from in _From.values) {
    group('a turn that opens ${from.words}:', () {
      for (final rests in const [Duration.zero, _tap, _long]) {
        testWidgets('a finger down before it, lifted ${rests.inMilliseconds} '
            'ms into it, ticks nothing', (tester) async {
          final s = await _on(tester, from);
          final at = tester.getCenter(find.byType(FaceDownCard).first);
          final finger = await tester.startGesture(at);
          await tester.pump(fingerFrame);
          await _opens(tester, s);
          await _frames(tester, rests);
          await finger.up();
          await s.settle(tester);
          _nothing(tester, s, 'down before the turn');
          await s.close(tester);
        });
      }

      for (final time in const [_tap, _long]) {
        testWidgets('landing 0.2 s into it ticks nothing, 0.4 s does '
            '(${time.inMilliseconds} ms down)', (tester) async {
          final s = await _on(tester, from);
          await _opens(tester, s);
          await tester.pump(_ms * 200);
          await _press(tester, tester.getCenter(_card('Ana')), time);
          await s.settle(tester);
          _nothing(tester, s, 'at 0.2 s');
          await s.close(tester);

          final later = await _on(tester, from);
          await _opens(tester, later);
          await tester.pump(_ms * 400);
          await _press(tester, tester.getCenter(_card('Ana')), time);
          await later.settle(tester);
          expect(_lifted(tester), ['Ana']);
          expect(_sent(later), hasLength(1));
          await later.close(tester);
        });
      }

      testWidgets('a slow first frame: the time starts once it is shown', (
        tester,
      ) async {
        final s = await _on(tester, from);
        await _opens(tester, s, slow: _ms * 500);
        await tester.pump(_ms * 200);
        await _press(tester, tester.getCenter(_card('Ana')), _tap);
        _nothing(tester, s, '0.2 s after it was shown');
        await tester.pump(_ms * 200);
        await _press(tester, tester.getCenter(_card('Ana')), _tap);
        expect(_lifted(tester), ['Ana']);
        await s.close(tester);
      });

      for (final (how, told, waits) in const [
        ('never told of a picture has the 0.3 s only', false, 300),
        ('told before, then is silent is waited for four seconds', true, 4000),
      ]) {
        testWidgets('a browser that $how', (tester) async {
          final s = await _on(tester, from);
          _browser(told: told);
          await _opens(tester, s);
          await _frames(tester, _ms * (waits - 100));
          await _press(tester, tester.getCenter(_card('Ana')), _tap);
          _nothing(tester, s, '0.1 s before the end');
          await _frames(tester, _ms * 100);
          await _press(tester, tester.getCenter(_card('Ana')), _tap);
          expect(_lifted(tester), ['Ana']);
          await s.close(tester);
        });
      }

      testWidgets('a browser that draws 1.3 s behind: the time starts once '
          'the turn is there', (tester) async {
        final s = await _on(tester, from);
        _browser(told: true);
        await _opens(tester, s);
        await _frames(tester, _ms * 1300);
        _tells(tester);
        await tester.pump(_ms * 200);
        await _press(tester, tester.getCenter(_card('Ana')), _tap);
        _nothing(tester, s, '0.2 s after it was there');
        await tester.pump(_ms * 350 - _ms * 200 - fingerFrame * 5);
        await _press(tester, tester.getCenter(_card('Ana')), _tap);
        expect(_lifted(tester), ['Ana']);
        await s.close(tester);
      });

      testWidgets('a hold on the own card shows it at once, a tap on it '
          'ticks nothing', (tester) async {
        final s = await _on(tester, from);
        await _opens(tester, s);
        await _press(tester, tester.getCenter(_own), _tap);
        _nothing(tester, s, 'a tap on "You"');
        final finger = await holdDown(tester, _own);
        expect(find.byType(HeldFace), findsOneWidget);
        await finger.up();
        await s.settle(tester);
        _nothing(tester, s, 'after a hold');
        await s.close(tester);
      });

      testWidgets('a screen reader ticks a card at once, and Choose takes '
          'it at once', (tester) async {
        final handle = tester.ensureSemantics();
        final s = await _on(tester, from);
        s.answerPost('/action/', 'game/choose_submitted_robber');
        await _opens(tester, s);
        final card = tester.getSemantics(_card('Ana'));
        card.owner!.performAction(card.id, SemanticsAction.tap);
        await tester.pump();
        expect(_lifted(tester), ['Ana']);
        if (from == _From.yourCard) await tester.pump(Motion.footWakes);
        await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
        await s.settle(tester);
        expect(s.posts('/action/'), 1);
        await s.close(tester);
        handle.dispose();
      });
    });
  }

  testWidgets('a hold on the own card goes on over the opening of a turn, and '
      'a tap across it ticks nothing', (tester) async {
    final s = await _on(tester, _From.firstTurn);
    final finger = await holdDown(tester, _own);
    expect(find.byType(HeldFace), findsOneWidget);
    await _opens(tester, s);
    await _frames(tester, _long);
    expect(find.byType(HeldFace), findsOneWidget);
    await finger.up();
    await s.settle(tester);
    expect(find.byType(HeldFace), findsNothing);
    _nothing(tester, s, 'held');
    await s.close(tester);

    final next = await _on(tester, _From.firstTurn);
    final tap = await tester.startGesture(tester.getCenter(_own));
    await _opens(tester, next);
    await tester.pump(fingerFrame);
    await tap.up();
    await next.settle(tester);
    _nothing(tester, next, 'tapped across it');
    await next.close(tester);
  });

  testWidgets('a hold begun as the turn opens is not cut short by it', (
    tester,
  ) async {
    final s = await _on(tester, _From.firstTurn);
    final finger = await tester.startGesture(tester.getCenter(_own));
    await _opens(tester, s);
    await _frames(tester, HoldToReveal.holdDelay + HoldToReveal.flip);
    expect(find.byType(HeldFace), findsOneWidget);
    await finger.up();
    await s.close(tester);
  });

  testWidgets('each turn asks the browser for its own picture, until it is '
      'told or four seconds are over', (tester) async {
    _browser(told: true);
    final guard = FootGuard();
    addTearDown(guard.dispose);
    await tester.pumpWidget(const SizedBox());
    Future<bool> asks() async {
      var drew = false;
      tester.binding.addPostFrameCallback((_) => drew = true);
      await tester.pump(_ms * 50);
      return drew;
    }

    Future<void> opens() async {
      guard.turn.opens();
      tester.binding.scheduleFrame();
      await tester.pump();
    }

    await opens();
    expect(await asks(), isTrue);
    _tells(tester);
    await asks();
    expect(await asks(), isFalse, reason: 'told');
    await opens();
    expect(await asks(), isTrue, reason: 'the second turn');
    for (var waited = 0; waited < 4000; waited += 50) {
      await asks();
    }
    expect(await asks(), isFalse, reason: 'four seconds are over');
    expect(guard.turn.early, isFalse);
  });

  testWidgets('a sheet that closes over the board opens no turn', (
    tester,
  ) async {
    final guard = FootGuard();
    addTearDown(guard.dispose);
    await tester.pumpWidget(const SizedBox());
    guard.turn.opens();
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(guard.turn.early, isTrue);
    await tester.pump(_ms * 400);
    guard.arrive(byHand: true, footStands: () => true);
    expect(guard.turn.early, isFalse);
  });

  for (final (what, moves) in [
    ("the other's hold", false),
    ("the other's scroll", true),
  ]) {
    testWidgets('two fingers on a card as a turn opens: one lifting ticks '
        'nothing and leaves $what', (tester) async {
      final guard = FootGuard();
      addTearDown(guard.dispose);
      final heard = <String>[];
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: GestureDetector(
            onLongPress: moves ? null : () => heard.add('hold'),
            onVerticalDragStart: moves ? (_) => heard.add('scroll') : null,
            child: CardMark(
              guard: guard,
              takes: true,
              child: GestureDetector(
                onTap: () => heard.add('tick'),
                behavior: HitTestBehavior.opaque,
              ),
            ),
          ),
        ),
      );
      final stays = await tester.startGesture(const Offset(200, 200));
      final lifts = await tester.startGesture(const Offset(300, 200));
      guard.turn.opens();
      tester.binding.scheduleFrame();
      await tester.pump(fingerFrame);
      await lifts.up();
      await tester.pump();
      expect(heard, isEmpty);
      if (moves) await stays.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(seconds: 1));
      expect(heard, [moves ? 'scroll' : 'hold']);
      await stays.up();
      await tester.pump();
      expect(heard, hasLength(1));
    });
  }

  testWidgets("the Doppelganger's next turn on the same board takes her tap "
      'at once: it follows from her own Choose', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_doppelganger_look'),
      learned: Cue.values.toSet(),
    );
    await s.settle(tester);
    s
      ..answerPost('/action/', 'game/choose_submitted_doppelganger_look')
      ..answerMe(recordedMe('me_choose_doppelganger_followup'));
    NightBoard board() => tester.widget(find.byType(NightBoard));
    final seat = board().seats.firstWhere((p) => p.id != board().selfId);
    await pressLikeAFinger(tester, _card(seat.name));
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    for (var i = 0; i < 400 && board().prompt.turn == 0; i++) {
      await tester.pump(_ms * 5);
    }
    expect(board().prompt.turn, 1);
    await tester.pump(fingerFrame);
    if (find.byType(HeldFace).evaluate().isNotEmpty) {
      await _press(tester, tester.getCenter(_card(seat.name)), fingerFrame);
    }
    await _press(tester, tester.getCenter(_card(NightCopy.left)), fingerFrame);
    expect(_lifted(tester), [NightCopy.left]);
    await s.close(tester);
  });
}
