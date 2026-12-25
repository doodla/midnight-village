import 'package:flutter/widgets.dart' show Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/card_back_scope.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/teach/hold_cue.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../helpers/component_sheet.dart';
import '../../helpers/sheet/sheet_data.dart';
import 'board_harness.dart';
import '../../helpers/finger.dart';

// The night board's own card, "You", lies face down like every other card
// (owner, 28 November 2026: "I remember saying the own role card should be
// hidden as well"): the back 04 shows, the role only while it is held. Every
// catalogue state is held to it too (the sweep, test/screen_cases/sweep_run.dart).

Finder get _own => find.byKey(OwnNightCard.boardKey);

FaceDownCard _card(WidgetTester tester) => tester.widget<FaceDownCard>(
  find.descendant(of: _own, matching: find.byType(FaceDownCard)),
);

void main() {
  for (final dress in Dress.values) {
    for (final viewer in Viewer.values) {
      testWidgets('${viewer.name}, ${dress.name}: "You" is the card back 04 '
          'shows, and only a hold shows the role', (tester) async {
        final harness = BoardHarness.of(viewer, dress: dress);
        await harness.pump(tester);
        expect(_own, findsOneWidget);
        final at = tester.element(_own);
        final me = harness.seats.firstWhere((s) => s.id == harness.selfId);
        final drawn = [
          for (final e
              in find
                  .descendant(of: _own, matching: find.byType(ArtPicture))
                  .evaluate())
            (e.widget as ArtPicture).image.path,
        ];
        expect(drawn.toSet(), {
          at.cardBack.path,
          at.skin.art.token(me.token!).path,
        }, reason: 'the back of 04 (`cardBack`) and the token, nothing else');
        final page = harness.face.pages.first;
        final name = page.name!;
        final secrets = {
          name,
          if (page.portrait case RoleFacePortrait(:final role))
            role.displayName,
        };
        // Her copied role's question says once, small, whose it is.
        final said = [
          if (viewer == Viewer.doppelgangerFollowUp)
            NightCopy.nowThe.fill({'role': name}),
        ];
        void hidden() {
          for (final secret in secrets) {
            expect(
              tester
                  .widgetList<Text>(find.textContaining(secret))
                  .map((text) => text.data),
              said,
              reason: secret,
            );
          }
        }

        hidden();

        final finger = await holdDown(tester, _own);
        expect(find.byType(HeldFace), findsOneWidget);
        expect(
          find.descendant(of: find.byType(HeldFace), matching: find.text(name)),
          findsOneWidget,
        );
        await finger.up();
        await tester.pump();
        expect(find.byType(HeldFace), findsNothing);
        hidden();
      });
    }
  }

  testWidgets('a role the night changed is not on the card either: the '
      'Doppelganger who copied someone shows the back', (tester) async {
    final harness = BoardHarness.of(
      Viewer.doppelgangerFollowUp,
      dress: Dress.paper,
    );
    await harness.pump(tester);
    final copied = NightReport.fromMe(
      Viewer.doppelgangerFollowUp.nightMe,
    ).windowOne;
    expect(copied, isA<CopiedResult>(), reason: 'the sample is her follow-up');
    expect(find.text((copied! as CopiedResult).role.displayName), findsNothing);
    expect(find.text(RoleId.doppelganger.displayName), findsNothing);
  });

  group('it stays a choice where the rules allow one', () {
    for (final viewer in [
      Viewer.seer,
      Viewer.robber,
      Viewer.troublemaker,
      Viewer.drunk,
      Viewer.loneWerewolf,
    ]) {
      testWidgets(
        '${viewer.name}: a tap on the face-down card picks it (lifted and '
        'ringed), the button says what passing is, a second tap unpicks',
        (tester) async {
          final harness = BoardHarness.of(viewer, dress: Dress.paper);
          await harness.pump(tester);
          final pass = harness.prompt.kind.pass;
          await tapCard(tester, NightCopy.you);
          expect(lifted(tester), [NightCopy.you]);
          expect(_card(tester).selected, isTrue);
          expect(find.byType(HeldFace), findsNothing);
          final (label, phase) = button(tester);
          expect(label, pass);
          expect(phase, isNot(ButtonPhase.locked));
          await tapCard(tester, NightCopy.you);
          expect(lifted(tester), isEmpty);
        },
      );
    }

    testWidgets('a tap at the card\'s top edge is a tap on the card, '
        'and the card is still a 44 or larger target', (tester) async {
      final harness = BoardHarness.of(Viewer.seer, dress: Dress.paper);
      await harness.pump(tester);
      final place = tester.getRect(_own);
      await pressAtLikeAFinger(tester, place.topCenter + const Offset(0, 2));
      await tester.pump();
      expect(lifted(tester), [NightCopy.you]);
      expect(place.width, greaterThanOrEqualTo(44));
      expect(place.height, greaterThanOrEqualTo(44));
    });
  });

  testWidgets('a screen reader hears "You" and nothing of the role', (
    tester,
  ) async {
    await BoardHarness.of(Viewer.seer, dress: Dress.paper).pump(tester);
    final card = _card(tester);
    expect(card.semanticLabel, NightCopy.you);
    expect(card.semanticHint, isNull);
  });

  testWidgets('the hold is taught as on 04: the ring on "You" only on a '
      'device that has never held a face', (tester) async {
    await BoardHarness.of(Viewer.seer, dress: Dress.paper).pump(tester);
    expect(
      find.descendant(of: _own, matching: find.byType(HoldCue)),
      findsOneWidget,
    );
  });

  testWidgets('once a face has been held, no ring', (tester) async {
    await BoardHarness.of(
      Viewer.seer,
      dress: Dress.paper,
      learned: const {Cue.hold},
    ).pump(tester);
    expect(
      find.descendant(of: _own, matching: find.byType(HoldCue)),
      findsNothing,
    );
  });
}
