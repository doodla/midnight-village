import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sign_turn.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/frame_pixels.dart';
import '../../helpers/screen_sweep.dart';
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/truncated_text.dart';
import 'board_harness.dart';

// "You" held on the night board by a role told its team. The face never lies
// on the board's title and clock, on any phone at any text size; and nothing
// else outside the face follows the role: the board of a role that met nobody
// is the same picture, held or not, and one that met its team differs only in
// the title, the signs and the words in the button's place (first-time play
// spec, section 8).

/// Sleepers in window 2: game 8's, and game 7's Villager.
const _sleepers = [
  'me_choose_prompt_insomniac',
  'me_choose_prompt_villager',
  'me_choose_prompt_werewolf_pack',
  'me_choose_prompt_mason',
  'me_choose_prompt_minion',
];

const _told = [
  'me_choose_prompt_werewolf_pack',
  'me_choose_prompt_mason',
  'me_choose_prompt_minion',
  'me_choose_prompt_werewolf_lone',
];

/// The Insomniac's phone, with the role the server recorded for [sample] and
/// what the night told it: one seat, so only the role differs.
Map<String, dynamic> _asOnePhone(String sample) {
  final me = recordedMe(_sleepers.first);
  final role = recordedMe(sample);
  (me['action_prompt'] as Map)['role_acting_as'] =
      (role['action_prompt'] as Map)['role_acting_as'];
  return {
    ...me,
    'your_role': role['your_role'],
    'night_results': role['night_results'],
  };
}

Future<void> _pump(
  WidgetTester tester,
  Map<String, dynamic> me, {
  required Size screen,
  double text = 1,
}) async {
  final harness = BoardHarness(me, dress: Dress.paper);
  await harness.pump(tester);
  sweepPhone(tester, screen);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('held, the team never covers the board\'s title or clock, three '
      'on it with long names too, on every phone and text size', (
    tester,
  ) async {
    for (final sample in _told) {
      for (final many in [false, true]) {
        final me = recordedMe(sample);
        if (many) {
          teamTold(me, withDoppelganger);
          tableOf(me, rename: longNames);
          teamTold(me, (told) => [for (final n in told) longNames[n] ?? n]);
        }
        for (final screen in sweepSizes) {
          for (final text in sweepScales) {
            await _pump(tester, me, screen: screen, text: text);
            final finger = await holdDown(tester, you);
            final face = tester.getRect(find.byType(HeldFace));
            expect(
              face.top,
              greaterThanOrEqualTo(
                tester.getRect(find.byType(ClockBanner)).bottom,
              ),
              reason:
                  '$sample${many ? ', three' : ''} at ${sizeLabel(screen)} '
                  'x$text covers the title and clock',
            );
            await finger.up();
            await tester.pump();
          }
        }
      }
    }
  });

  testWidgets('a lone Werewolf holding her card still has what to do: the '
      'board\'s title and button, whole, uncovered and read aloud, on every '
      'phone and text size', (tester) async {
    final semantics = tester.ensureSemantics();
    final me = recordedMe('me_choose_prompt_werewolf_lone');
    for (final screen in sweepSizes) {
      for (final text in [...sweepScales, 2.0]) {
        await _pump(tester, me, screen: screen, text: text);
        final finger = await holdDown(tester, you);
        final face = tester.getRect(find.byType(HeldFace));
        final at = '${sizeLabel(screen)} x$text';
        expect(truncatedText(tester), isEmpty, reason: at);
        for (final word in [
          NightCopy.loneWerewolfTitle,
          NightCopy.chooseNone,
        ]) {
          final words = tester.getRect(find.text(word));
          expect(words.overlaps(face), isFalse, reason: '$word at $at');
          expect(
            (Offset.zero & screen).expandToInclude(words),
            Offset.zero & screen,
            reason: '$word at $at: on the screen',
          );
          expect(
            find.semantics.byLabel(RegExp(RegExp.escape(word))),
            findsAtLeast(1),
            reason: '$word at $at: read aloud while she holds',
          );
        }
        await finger.up();
        await tester.pump();
      }
    }
    semantics.dispose();
  });

  testWidgets('a bystander sees the same board whatever role sleeps: not '
      'held, the same picture but for a met team\'s title, signs and button; '
      'held, the same outside the face too', (tester) async {
    const screen = Size(390, 844);
    var tells = <Rect>[];
    Future<(FramePixels, FramePixels, Rect)> drawn(String sample) async {
      await _pump(tester, _asOnePhone(sample), screen: screen);
      tells = [
        tester.getRect(find.byType(ClockBanner)),
        tester.getRect(find.byType(PrimaryButton)),
        for (final sign in find.byType(SignTurn).evaluate())
          if ((sign.widget as SignTurn).role != null)
            tester.getRect(find.byWidget(sign.widget)).inflate(_signShadow),
      ];
      final closed = await FramePixels.of(tester);
      final finger = await holdDown(tester, you);
      final held = await FramePixels.of(tester);
      final face = tester.getRect(find.byType(HeldFace));
      await finger.up();
      await tester.pump();
      return (closed, held, face);
    }

    /// The first pixel that differs outside [but], the paper's shadow with it.
    (int, int)? differs(
      FramePixels a,
      FramePixels b, {
      List<Rect> but = const [],
    }) {
      final left = a.cells.iterator;
      final right = b.cells.iterator;
      while (left.moveNext() && right.moveNext()) {
        final (x, y, pixel) = left.current;
        if (pixel != right.current.$3 &&
            !but.any((r) => r.contains(Offset(x.toDouble(), y.toDouble())))) {
          return (x, y);
        }
      }
      return null;
    }

    final (closed, held, face) = await drawn(_sleepers.first);
    expect(differs(closed, held), isNotNull, reason: 'a hold shows the face');
    for (final sample in _sleepers.skip(1)) {
      final (otherClosed, otherHeld, otherFace) = await drawn(sample);
      final met = sample != 'me_choose_prompt_villager';
      expect(tells.length, met ? greaterThan(2) : 2, reason: sample);
      expect(
        differs(otherClosed, closed, but: met ? tells : const []),
        isNull,
        reason: '$sample at rest',
      );
      expect(otherFace.bottom, face.bottom, reason: sample);
      expect(
        differs(
          otherHeld,
          held,
          but: [
            if (met) ...tells,
            Rect.fromLTRB(
              0,
              math.min(face.top, otherFace.top) - _shadow,
              screen.width,
              face.bottom + _shadow,
            ),
          ],
        ),
        isNull,
        reason: '$sample held',
      );
    }
  });
}

/// How far the shadow of a held paper's torn corner falls outside it.
const _shadow = 48.0;

/// The same for a turned sign's disc.
const _signShadow = 32.0;
