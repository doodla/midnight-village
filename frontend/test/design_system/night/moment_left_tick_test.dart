import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/component_sheet.dart' show learnedOverrides;
import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/still_screen.dart';

// The second the night's clock reaches 0, its title turns to the line for
// those who still owe a choice, and the board under it is not touched.

const _line = 'A moment left. Choose cards.';
const _one = 'A moment left. Choose a card.';
const _two = 'A moment left. Choose 2 cards.';

void main() {
  testWidgets('the clock reaching 0 turns the title by itself: the number, '
      'the title and nothing under them move', (tester) async {
    final me = recordedMe('me_choose_prompt_seer');
    final prompt = ChoosePrompt.fromMe(me);
    final deadline = DateTime.parse(me['deadline'] as String);
    var now = deadline.subtract(const Duration(milliseconds: 2500));
    Duration until(DateTime moment) => moment.difference(now);
    await pumpSkinned(
      tester,
      ProviderScope(
        overrides: learnedOverrides(Cue.values.toSet()),
        child: NightBoard(
          seats: NightSeat.seatsOf(me),
          selfId: me['player_id'] as int,
          prompt: prompt,
          face: NightReport.fromMe(me).you(prompt),
          countdown: Countdown.to(deadline, until: until),
          extraSeconds: 10,
          onChoose: (_, _) async => ChooseAnswer.taken,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final cards = find.byType(FaceDownCard);
    List<Rect> places() => [
      for (var i = 0; i < cards.evaluate().length; i++)
        tester.getRect(cards.at(i)),
    ];
    final banner = tester.getRect(find.byType(ClockBanner));
    final before = places();
    expect(find.text(prompt.kind.title), findsOneWidget);
    expect(await clockTickProblems(tester), isEmpty);

    now = deadline.subtract(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump();
    expect(find.text('1 s'), findsOneWidget);
    expect(find.text(_line), findsNothing);

    now = deadline;
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    expect(find.text('0 s'), findsOneWidget);
    expect(find.text(_line), findsOneWidget);
    expect(find.text(prompt.kind.title), findsNothing);
    expect(tester.getRect(find.byType(ClockBanner)), banner);
    expect(places(), before);
    expect(await clockTickProblems(tester), isEmpty);

    // Read back a little earlier, the clock stays at 0 and so does the line.
    now = deadline.subtract(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0 s'), findsOneWidget);
    expect(find.text(_line), findsOneWidget);
  });

  testWidgets('while the server\'s time is not known the turn keeps its own '
      'title; told that it is past the deadline, the line comes at once', (
    tester,
  ) async {
    final me = recordedMe('me_choose_prompt_seer');
    final prompt = ChoosePrompt.fromMe(me);
    final moved = ValueNotifier(0);
    addTearDown(moved.dispose);
    Duration? left;
    await pumpSkinned(
      tester,
      ProviderScope(
        overrides: learnedOverrides(Cue.values.toSet()),
        child: NightBoard(
          seats: NightSeat.seatsOf(me),
          selfId: me['player_id'] as int,
          prompt: prompt,
          face: NightReport.fromMe(me).you(prompt),
          countdown: Countdown.to(
            DateTime.parse(me['deadline'] as String),
            until: (_) => left,
            moved: moved,
          ),
          extraSeconds: 10,
          onChoose: (_, _) async => ChooseAnswer.taken,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final banner = tester.getRect(find.byType(ClockBanner));
    expect(find.text(prompt.kind.title), findsOneWidget);
    expect(find.text(_line), findsNothing);
    expect(find.textContaining(RegExp(r'\d s$')), findsNothing);

    left = Duration.zero;
    moved.value++;
    await tester.pump();
    expect(find.text('0 s'), findsOneWidget);
    expect(find.text(_line), findsOneWidget);
    expect(tester.getRect(find.byType(ClockBanner)), banner);
  });

  for (final (size, scale) in [
    (const Size(360, 560), 2.0),
    (const Size(360, 560), 1.0),
    (const Size(320, 568), 1.6),
    (const Size(411, 784), 1.0),
  ]) {
    testWidgets('at ${size.width.round()}x${size.height.round()}, text '
        'x$scale, every role: the line whole on two lines, the clock whole, '
        'no card moved', (tester) async {
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final role in ['seer', 'robber', 'troublemaker', 'drunk']) {
        final me = recordedMe('me_choose_prompt_$role');
        final prompt = ChoosePrompt.fromMe(me);
        Future<List<Rect>> at(Countdown countdown) async {
          await pumpSkinned(
            tester,
            ProviderScope(
              overrides: learnedOverrides(Cue.values.toSet()),
              child: NightBoard(
                seats: NightSeat.seatsOf(me),
                selfId: me['player_id'] as int,
                prompt: prompt,
                face: NightReport.fromMe(me).you(prompt),
                countdown: countdown,
                extraSeconds: 10,
                onChoose: (_, _) async => ChooseAnswer.taken,
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));
          final cards = find.byType(FaceDownCard);
          return [
            tester.getRect(find.byType(ClockBanner)),
            for (var i = 0; i < cards.evaluate().length; i++)
              tester.getRect(cards.at(i)),
          ];
        }

        final running = await at(const Countdown.held(1, share: 0.1));
        expect(find.text(prompt.kind.title), findsOneWidget);
        final ended = await at(const Countdown.held(0, share: 0.1));
        expect(ended, running, reason: role);

        final banner = tester.getRect(find.byType(ClockBanner));
        final line = switch (role) {
          'troublemaker' => _two,
          'seer' => _line,
          _ => _one,
        };
        for (final words in [line, '0 s']) {
          final shown = find.descendant(
            of: find.byType(ClockBanner),
            matching: find.text(words),
          );
          final drawn = tester.renderObject<RenderParagraph>(
            find.descendant(of: shown, matching: find.byType(RichText)),
          );
          expect(drawn.didExceedMaxLines, isFalse, reason: '$role, $words');
          final box = tester.getRect(shown);
          expect(banner.contains(box.topLeft), isTrue, reason: words);
          expect(banner.contains(box.bottomRight), isTrue, reason: words);
        }
      }
    });
  }

  for (final (size, scale) in [
    (const Size(360, 560), 2.0),
    (const Size(411, 784), 1.0),
  ]) {
    testWidgets('at ${size.width.round()}x${size.height.round()}, text '
        'x$scale, one card tapped, then both: the banner keeps its place for '
        'each line', (tester) async {
      tester.view
        ..physicalSize = size * 3
        ..devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final me = recordedMe('me_choose_prompt_troublemaker');
      final prompt = ChoosePrompt.fromMe(me);
      Future<Rect> at(int seconds) async {
        await pumpSkinned(
          tester,
          ProviderScope(
            overrides: learnedOverrides(Cue.values.toSet()),
            child: NightBoard(
              seats: NightSeat.seatsOf(me),
              selfId: me['player_id'] as int,
              prompt: prompt,
              face: NightReport.fromMe(me).you(prompt),
              countdown: Countdown.held(seconds, share: 0.1),
              extraSeconds: 10,
              onChoose: (_, _) async => ChooseAnswer.taken,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        return tester.getRect(find.byType(ClockBanner));
      }

      final running = await at(1);
      for (final (card, line) in [
        ('Ana', 'A moment left. Choose 1 more.'),
        ('Ben', 'A moment left.'),
      ]) {
        await at(1);
        await pressLikeAFinger(
          tester,
          find.ancestor(
            of: find.text(card),
            matching: find.byType(FaceDownCard),
          ),
        );
        expect(await at(1), running, reason: '$card tapped');
        expect(find.text(prompt.kind.title), findsOneWidget);
        expect(await at(0), running, reason: line);
        expect(find.text(line), findsOneWidget);
      }
    });
  }

  testWidgets('a board kept past its turn never asks for a card', (
    tester,
  ) async {
    final me = recordedMe('me_choose_prompt_seer');
    final prompt = ChoosePrompt.fromMe(me);
    await pumpSkinned(
      tester,
      ProviderScope(
        overrides: learnedOverrides(Cue.values.toSet()),
        child: NightBoard(
          seats: NightSeat.seatsOf(me),
          selfId: me['player_id'] as int,
          prompt: prompt,
          face: NightReport.fromMe(me).you(prompt),
          countdown: Countdown.over,
          extraSeconds: 10,
          onChoose: (_, _) async => ChooseAnswer.taken,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(prompt.kind.title), findsOneWidget);
    expect(find.textContaining('A moment left.'), findsNothing);
  });
}
