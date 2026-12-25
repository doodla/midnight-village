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
import 'package:midnight_village/design_system/feel/double_press.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/story_samples.dart';

final _nights = {...allNights, ...worstNights};

/// The talk of [night] on a phone of [size], its card over it.
Future<void> _morning(
  WidgetTester tester,
  Map<String, dynamic> night,
  Size size, {
  double scale = 1,
  bool card = true,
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
        onReady: () {},
        card: card
            ? NightCard(
                face: NightReport.fromMe(
                  me,
                ).you(ChoosePrompt.fromMe(me), talk: true),
                waits: true,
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
        'to its last line, and the lift puts it in', (tester) async {
      await _morning(tester, me(), const Size(360, 640), scale: 2);
      final finger = await tester.startGesture(
        tester.getCenter(find.byType(HeldFace)),
      );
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
      expect(find.byType(HeldFace), findsNothing);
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
}
