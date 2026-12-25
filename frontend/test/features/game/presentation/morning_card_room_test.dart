// The card after the night over the talk (`NightCardOver`): whole at normal
// text on the smallest phones that hold it, and where large text makes it
// taller than its room it slides with the finger on it, so no word is out of
// reach. And the held envelope's own words are clear of its open flap.

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_card.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/feel/double_press.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../../../helpers/finger.dart';
import '../../../helpers/game_events.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/story_samples.dart';
import '../../../helpers/shell_setup.dart';

final _nights = {...allNights, ...worstNights};

/// The talk of [night] on a phone of [size], its card over it.
Future<void> _morning(
  WidgetTester tester,
  Map<String, dynamic> night,
  Size size, {
  double scale = 1,
  bool card = true,
  bool waits = true,
  VoidCallback? onReady,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final me = turnOver(night);
  await pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: TalkView(
        me: GameMe.fromJson(night),
        clock: null,
        onReady: onReady ?? () {},
        card: card
            ? NightCard(
                face: NightReport.fromMe(
                  me,
                ).you(ChoosePrompt.fromMe(me), talk: true),
                waits: waits,
              )
            : null,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump(const Duration(seconds: 2));
}

/// How far the card can slide.
double _more(WidgetTester tester) => [
  for (final s in tester.stateList<ScrollableState>(
    find.descendant(
      of: find.byType(HeldFace),
      matching: find.byType(Scrollable),
    ),
  ))
    s.position.maxScrollExtent - s.position.pixels,
].fold(0, (most, more) => more > most ? more : most);

void main() {
  for (final MapEntry(key: night, value: me) in _nights.entries) {
    testWidgets('$night: at 360x640 the morning card is whole, clear of the '
        'button', (tester) async {
      await _morning(tester, me(), const Size(360, 640));
      expect(_more(tester), 0);
      expect(
        tester.getRect(find.byType(HeldFace)).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(DoublePressOnce)).top),
      );
    });

    testWidgets('$night: at twice the text a finger slides the morning card '
        'to its last line, where the lift leaves it; a touch puts it in', (
      tester,
    ) async {
      await _morning(tester, me(), const Size(360, 640), scale: 2);
      final spot = tester.getCenter(find.byType(HeldFace));
      final finger = await tester.startGesture(spot);
      await tester.pump(const Duration(seconds: 1));
      final more = _more(tester);
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(const Offset(0, -40));
        await tester.pump();
      }
      expect(_more(tester), 0, reason: 'it had $more to slide');
      expect(find.byType(HeldFace), findsOneWidget);
      await finger.up();
      await tester.pumpAndSettle();
      if (more > 0) {
        expect(find.byType(HeldFace), findsOneWidget);
        expect(_more(tester), 0, reason: 'it stays where it was slid to');
        await pressAtLikeAFinger(tester, spot);
        await tester.pumpAndSettle();
      }
      expect(find.byType(HeldFace), findsNothing);
    });
  }

  testWidgets('a flick slides it too and leaves it; one that waits for nobody '
      'has its reading time over again, then goes in', (tester) async {
    await _morning(
      tester,
      _nights['robber']!(),
      const Size(360, 640),
      scale: 2,
      waits: false,
    );
    final before = _more(tester);
    expect(before, greaterThan(0));
    await tester.flingFrom(
      tester.getCenter(find.byType(HeldFace)),
      const Offset(0, -60),
      2000,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(HeldFace), findsOneWidget);
    expect(_more(tester), lessThan(before));
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.byType(HeldFace), findsNothing);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('at 360x640, text x$scale, the clock and "Ready to vote" are '
        'free while the card lies over the envelope', (tester) async {
      for (final MapEntry(key: night, value: me) in _nights.entries) {
        var ready = 0;
        await tester.pumpWidget(const SizedBox());
        await _morning(
          tester,
          me(),
          const Size(360, 640),
          scale: scale,
          onReady: () => ready++,
        );
        final card = tester.getRect(find.byType(HeldFace));
        final clock = find.byType(ClockBanner);
        final button = find.byType(PrimaryButton).last;
        expect(card.overlaps(tester.getRect(clock)), isFalse, reason: night);
        expect(card.overlaps(tester.getRect(button)), isFalse, reason: night);
        expect(clock.hitTestable(), findsOneWidget, reason: night);
        await pressLikeAFinger(tester, button);
        await tester.pump();
        expect(ready, 1, reason: night);
        await tester.pumpAndSettle();
      }
    });
  }

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'held at 360x640, text x$scale, the envelope\'s words are clear '
      'of its open flap',
      (tester) async {
        await _morning(
          tester,
          _nights['robber']!(),
          const Size(360, 640),
          scale: scale,
          card: false,
        );
        final finger = await holdDown(tester, find.byType(SealedNote));
        addTearDown(finger.up);
        await tester.pump(const Duration(seconds: 2));
        final note = find.byType(SealedNote);
        expect(tester.widget<SealedNote>(note).slim, isTrue);
        final words = tester.renderObject<RenderParagraph>(
          find.descendant(of: note, matching: find.byType(RichText)).first,
        );
        final font = words.textScaler.scale(words.text.style!.fontSize!);
        final base =
            words.localToGlobal(Offset.zero).dy +
            words.getDryBaseline(words.constraints, TextBaseline.alphabetic)!;
        // A capital is about seven tenths of its size tall.
        expect(
          base - font * 0.7,
          greaterThanOrEqualTo(tester.getRect(note).top + SealedNote.lowFlap),
        );
        expect(base, lessThan(tester.getRect(note).bottom));
      },
    );
  }

  for (final byDay in [false, true]) {
    testWidgets('slid on the night board and let go of '
        '${byDay ? 'after' : 'before'} the talk came, it is still to be read '
        'there', (tester) async {
      const ms = Duration(milliseconds: 1);
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_choose_prompt_minion'),
        learned: Cue.values.toSet(),
        textScale: 2,
      );
      Future<void> runs(int time) async {
        for (var t = 0; t < time; t += 20) {
          s.waited += ms * 20;
          await tester.pump(ms * 20);
        }
      }

      await s.settle(tester);
      s.answerPost('/night-results/seen/', 'game/night_results_seen');
      await pressLikeAFinger(tester, find.byType(OwnNightCard));
      await runs(400);
      expect(_more(tester), greaterThan(0));
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(HeldFace)),
      );
      for (var i = 0; i < 5; i++) {
        await finger.moveBy(const Offset(0, -20));
        await runs(20);
      }
      if (!byDay) await finger.up(timeStamp: ms * 600);
      await runs(100);
      final talk = recordedMe('me_discussion_choose_minion');
      s.answerMe(talk);
      s.ws.addServerEvent(GameEvents.ownView(talk));
      s.ws.addServerEvent(GameEvents.phaseChange(phase: 'discussion'));
      await runs(700);
      if (byDay) await finger.up(timeStamp: ms * 1500);
      await runs(2000);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(find.byType(HeldFace), findsOneWidget);
      await runs(30000);
      expect(find.byType(HeldFace), findsNothing, reason: 'read, it covers');
      await s.close(tester);
    });
  }
}
