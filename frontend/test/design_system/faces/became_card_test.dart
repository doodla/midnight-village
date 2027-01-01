import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/faces/step_pictures.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/screen_sweep.dart'
    show sizeLabel, sweepScales, sweepSizes;
import '../../helpers/sheet/became_samples.dart';
import '../../helpers/truncated_text.dart';

// The Doppelganger's card once her look is back, drawn: her new role leads,
// with whatever her night told her under it, whole on every phone.

FaceContent _of(Map<String, dynamic> me) =>
    NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));

void main() {
  final faces = <String, FaceContent>{
    for (final role in copiedNights.keys) ...{
      '${role.name}, just copied': _of(lookAnswered(role)),
      if (role != RoleId.insomniac)
        '${role.name}, the night over': _of(nightOver(role)),
    },
    for (final some in ['one', 'none'])
      'minion, $some': _of(minionAnswered('doppelganger-minion-$some')),
  };

  Future<void> pumpOn(
    WidgetTester tester,
    FaceContent face,
    Size screen, {
    double text = 1,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSkinned(
      tester,
      DressScope(
        dress: Dress.paper,
        child: MediaQuery(
          data: MediaQueryData(
            size: screen,
            textScaler: TextScaler.linear(text),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: HeldFace.widthFor(screen.width),
              maxHeight: screen.height * 0.63,
            ),
            child: HeldFace(content: face, page: 0),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('its name is the biggest thing said, over the cards of its '
      'team', (tester) async {
    double sizeOf(Element text) => (text.widget as Text).style!.fontSize!;
    for (final MapEntry(key: name, value: face) in faces.entries) {
      final page = face.pages.first;
      await pumpOn(tester, face, const Size(412, 844));
      expect(truncatedText(tester), isEmpty, reason: name);
      if (page.name case final role?) {
        final title = find
            .descendant(of: find.byType(HeldFace), matching: find.text(role))
            .first;
        final said = find.descendant(
          of: find.byType(HeldFace),
          matching: find.byType(Text),
        );
        for (final other in said.evaluate()) {
          if (other == title.evaluate().single) continue;
          expect(
            sizeOf(title.evaluate().single),
            greaterThan(sizeOf(other)),
            reason: '$name: ${(other.widget as Text).data}',
          );
        }
        final portrait = find
            .descendant(
              of: find.byType(HeldFace),
              matching: find.byType(StepCard),
            )
            .first;
        final names = page.steps!.act.whereType<CardPiece>();
        for (final CardPiece(label: mate) in names) {
          final card = find.widgetWithText(StepPicture, mate).first;
          expect(
            tester.getTopLeft(card).dx,
            greaterThan(tester.getTopRight(portrait).dx),
            reason: '$name: $mate beside her own card',
          );
          expect(
            tester.getTopLeft(card).dy,
            greaterThan(tester.getBottomLeft(title).dy),
            reason: '$name: $mate under the role',
          );
        }
      }
    }
  });

  testWidgets('nothing is cut on any sweep phone or text size, a team of '
      'long names whole and at the reading floor', (tester) async {
    const long = {
      'Cleo': 'Philippa Ravenscroft',
      'Esme': 'Constantina Bellweth',
    };
    final me = lookAnswered(RoleId.minion);
    final info =
        ((me['night_results'] as List).last as Map)['revealed_info'] as Map;
    info['teammate_names'] = long.values.toList();
    final all = {...faces, 'minion, long names': _of(me)};
    for (final screen in sweepSizes) {
      for (final text in sweepScales) {
        for (final MapEntry(key: name, value: face) in all.entries) {
          await pumpOn(tester, face, screen, text: text);
          final at = '$name at ${sizeLabel(screen)} x$text';
          expect(truncatedText(tester), isEmpty, reason: at);
        }
        for (final mate in long.values) {
          final drawn = find.descendant(
            of: find.byType(StepCard),
            matching: find.text(mate),
          );
          expect(drawn, findsOneWidget, reason: '$mate whole');
          final paragraph = tester.renderObject<RenderParagraph>(drawn);
          expect(
            paragraph.textScaler.scale(paragraph.text.style!.fontSize!),
            greaterThanOrEqualTo(ReadingFloor.act - 0.01),
            reason: '$mate at ${sizeLabel(screen)} x$text',
          );
        }
      }
    }
  });
}
