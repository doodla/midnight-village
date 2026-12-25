import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/shell_setup.dart';

// A finger that landed at any moment round `HoldToReveal.holdDelay` before its
// screen goes, so in some of them the hold opens in the change's first frame.

const _frame = Duration(milliseconds: 16);

void main() {
  for (final (name, me, card, next, going, arriving, turns) in [
    (
      '04 to 06, the card in the hand',
      'me_look_ready',
      FaceDownCard,
      'me_choose_prompt_seer',
      YourCardScreen,
      NightScreen,
      true,
    ),
    (
      '06 to the talk, You',
      'me_choose_prompt_seer',
      OwnNightCard,
      'me_talk_ready',
      NightScreen,
      TalkScreen,
      false,
    ),
  ]) {
    group(name, () {
      for (var ms = 80; ms <= 128; ms += 4) {
        testWidgets('the finger down $ms ms before', (tester) async {
          final s = await ShellSetup.pump(
            tester,
            recordedMe(me),
            learned: Cue.values.toSet(),
            before: (s) => s.answerNightResultsSeen(),
          );
          await s.settle(tester);
          final finger = await tester.startGesture(
            tester.getCenter(find.byType(card)),
          );
          await tester.pump(Duration(milliseconds: ms));
          s
            ..answerMe(recordedMe(next))
            ..resume();
          var up = false;
          var gone = Duration.zero;
          for (var i = 0; i < 200; i++) {
            await tester.pump(_frame);
            final face = tester.any(find.byType(HeldFace));
            if (!tester.any(find.byType(arriving))) {
              up = face;
              continue;
            }
            // Up before the change, the card in the hand turns back.
            final turning = turns && up && gone <= HoldToReveal.flip * 2;
            if (!turning) expect(face, isFalse, reason: '$gone into it');
            gone += _frame;
          }
          expect(gone, greaterThan(Duration.zero));
          expect(find.byType(going), findsNothing);
          await finger.up();
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(HeldFace), findsNothing);
          expect(tester.takeException(), isNull);
          await s.close(tester);
        });
      }
    });
  }
}
