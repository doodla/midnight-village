import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/pump_skinned.dart';
import '../../helpers/screen_sweep.dart'
    show sizeLabel, sweepScales, sweepSizes;
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/truncated_text.dart';

// A face is the role card (S04). On 04 it fills the face-down card's frame, and
// comes down over the button and the tags where they leave that frame low. On
// every phone and text size it is measured held, on the real screen:
// the portrait keeps at least [HeldFace.minPortraitShare] of the card's
// width (a face, whole), the words step down to the compact type before the
// card is set smaller, and nothing is cut. Drawn over a screen, a face is as
// tall as its words and portrait need: no empty lower half.

/// The face's own FittedBox (the name's line has another), and how much it
/// sets its content smaller: 1 when it fits.
double _scale(WidgetTester tester) {
  final face = find
      .descendant(of: find.byType(HeldFace), matching: find.byType(FittedBox))
      .first;
  final fitted = tester.renderObject<RenderBox>(face);
  final content = tester.renderObject<RenderBox>(
    find.descendant(of: face, matching: find.byType(SizedBox)).first,
  );
  return fitted.size.height / content.size.height;
}

/// The portrait's height over the card's inner width.
double _portraitShare(WidgetTester tester) {
  final portrait = find
      .descendant(of: find.byType(HeldFace), matching: find.byType(ClipRRect))
      .first;
  final content = find
      .descendant(of: find.byType(HeldFace), matching: find.byType(FittedBox))
      .first;
  return tester.getSize(portrait).height /
      tester
          .renderObject<RenderBox>(
            find.descendant(of: content, matching: find.byType(SizedBox)).first,
          )
          .size
          .width;
}

/// The smallest of the card's lines (its body type, not the name or the
/// tag), as drawn after any setting smaller.
double _linesDrawnAt(WidgetTester tester) {
  final type = SkinId.fallback.skin.typography;
  final body = {type.body.fontSize, type.bodyLarge.fontSize};
  final sizes = [
    for (final element
        in find
            .descendant(
              of: find.byType(HeldFace),
              matching: find.byType(RichText),
            )
            .evaluate())
      if ((element.widget as RichText).text.style?.fontSize case final size?
          when body.contains(size))
        (element.widget as RichText).textScaler.scale(size),
  ];
  return sizes.reduce((a, b) => a < b ? a : b) * _scale(tester);
}

/// 04's held face on a [size] phone at [textScale], as the real screen lays it
/// out, whole on the phone: the smaller of the look before Ready and after it
/// with Esme ready too (the tags in the button's place); they are the same
/// size, and the face is checked in the smaller should they part.
Future<Size> _frameOf(
  WidgetTester tester,
  Size size, {
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  final frames = <Size>[];
  for (final me in [
    recordedMe('me_look_stage'),
    pendingOnly(recordedMe('me_look_ready'), {'Ben', 'Cleo', 'Dev'}),
  ]) {
    final shell = await ShellSetup.pump(tester, me, textScale: textScale);
    await shell.settle(tester);
    final held = await holdDown(tester, find.byType(FaceDownCard));
    final face = tester.getRect(find.byType(HeldFace));
    expect((Offset.zero & size).intersect(face), face);
    frames.add(face.size);
    await held.up();
    await shell.settle(tester);
    await shell.close(tester);
  }
  return frames.reduce((a, b) => a.height <= b.height ? a : b);
}

void main() {
  // Every phone and text size checked: the face whole, nothing cut. Where
  // [floor] is true the lines are at the reading floor too; on the small
  // phones at larger text the longest roles are set smaller (the type has
  // already stepped down; the role text is what it is) and the least is
  // checked to stay legible.
  const cases = [
    (phone: Size(390, 844), text: 1.0, floor: true),
    (phone: Size(390, 844), text: 1.3, floor: true),
    (phone: Size(360, 640), text: 1.0, floor: true),
    (phone: Size(360, 640), text: 1.3, floor: false),
    (phone: Size(320, 568), text: 1.0, floor: false),
    (phone: Size(320, 568), text: 1.3, floor: false),
  ];
  for (final (:phone, :text, :floor) in cases) {
    final name = '${phone.width.toInt()} x ${phone.height.toInt()}';
    testWidgets('04 on a $name phone at text x$text: every role card keeps '
        'a whole face${floor ? ', its lines at the reading floor' : ''}, '
        'nothing cut', (tester) async {
      addTearDown(tester.view.reset);
      final frame = await _frameOf(tester, phone, textScale: text);
      for (final role in RoleId.values) {
        await pumpSkinned(
          tester,
          MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: SizedBox.fromSize(
              size: frame,
              child: HeldFace(
                content: FaceContent.roleText(role),
                page: 0,
                fill: true,
              ),
            ),
          ),
        );
        // A cramped card steps its words down on the next frame.
        await tester.pump();
        expect(tester.getSize(find.byType(HeldFace)), frame);
        expect(
          _portraitShare(tester),
          greaterThanOrEqualTo(HeldFace.minPortraitShare - 0.01),
          reason: '${role.name}: never a strip',
        );
        expect(truncatedText(tester), isEmpty, reason: role.name);
        expect(
          _linesDrawnAt(tester),
          greaterThanOrEqualTo(floor ? ReadingFloor.act : 10),
          reason: role.name,
        );
      }
    });
  }

  testWidgets('drawn over a screen it is as tall as its words and a portrait '
      'of its own shape, no taller; with less room the portrait gives way', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final face = Viewer.seer.you;
    Future<Size> pumpIn(double room) async {
      await pumpSkinned(
        tester,
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 342, maxHeight: room),
          child: HeldFace(content: face, page: 0),
        ),
      );
      await tester.pump();
      return tester.getSize(find.byType(HeldFace));
    }

    final roomy = await pumpIn(800);
    expect(roomy.height, lessThan(800), reason: 'no empty lower half');
    final tight = await pumpIn(roomy.height - 100);
    expect(tight.height, roomy.height - 100);
    expect(_scale(tester), 1, reason: 'the portrait gave way, not the words');
  });

  testWidgets('a role\'s art is never cropped: its window takes the art\'s '
      'own shape, whatever room the card has', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final art = SkinId.fallback.skin.art.rolePixels.aspectRatio;
    for (final role in RoleId.values) {
      for (final room in const [
        Size(312, 380),
        Size(312, 560),
        Size(342, 700),
      ]) {
        await pumpSkinned(
          tester,
          Center(
            child: SizedBox.fromSize(
              size: room,
              child: HeldFace(
                content: FaceContent.roleText(role),
                page: 0,
                fill: true,
              ),
            ),
          ),
        );
        await tester.pump();
        final window = tester.getSize(
          find
              .descendant(
                of: find.byType(HeldFace),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        expect(
          window.width / window.height,
          moreOrLessEquals(art, epsilon: 0.01),
          reason: '${role.name} in $room',
        );
      }
    }
  });

  testWidgets('04\'s art is as large as the room allows: on a tall phone it is '
      'close to the card\'s inner width, centred, never cropped', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final (phone, least) in const [
      (Size(412, 915), 0.8),
      (Size(390, 844), 0.7),
      (Size(360, 780), 0.55),
      (Size(360, 640), 0.34),
    ]) {
      final frame = await _frameOf(tester, phone);
      final inner = frame.width - HeldFace.padding.horizontal;
      for (final role in [RoleId.werewolf, RoleId.minion]) {
        await pumpSkinned(
          tester,
          Center(
            child: SizedBox.fromSize(
              size: frame,
              child: HeldFace(
                content: FaceContent.roleText(role),
                page: 0,
                fill: true,
              ),
            ),
          ),
        );
        await tester.pump();
        final art = find
            .descendant(
              of: find.byType(HeldFace),
              matching: find.byType(ClipRRect),
            )
            .first;
        final window = tester.getRect(art);
        final card = tester.getRect(find.byType(HeldFace));
        expect(
          window.width,
          greaterThanOrEqualTo(inner * least),
          reason: '${role.name} on $phone',
        );
        expect(
          window.left - card.left,
          moreOrLessEquals(card.right - window.right, epsilon: 0.5),
          reason: 'the paper beside the art is equal on both sides',
        );
      }
    }
  });

  group('a role told its team (#341): the end board\'s cards', () {
    FaceContent faceOf(String name, {Map<String, String> rename = const {}}) {
      final me = recordedMe(name);
      for (final result in (me['night_results'] as List).cast<Map>()) {
        final info = result['revealed_info'] as Map;
        if (info['teammate_names'] case final List told) {
          info['teammate_names'] = [
            for (final n in told.cast<String>()) rename[n] ?? n,
          ];
        }
      }
      return NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));
    }

    FaceContent nobodyOf(String name) {
      final me = recordedMe(name);
      for (final result in (me['night_results'] as List).cast<Map>()) {
        (result['revealed_info'] as Map)['teammate_names'] = <String>[];
      }
      return NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));
    }

    Future<double> heightOf(
      WidgetTester tester,
      FaceContent face, {
      Size screen = const Size(412, 915),
      double text = 1,
    }) async {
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
                maxHeight: screen.height * 0.8,
              ),
              child: HeldFace(content: face, page: 0),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getSize(find.byType(HeldFace)).height;
    }

    Finder cards() => find.descendant(
      of: find.byType(HeldFace),
      matching: find.byType(BoardCard),
    );

    const teams = [
      'me_choose_prompt_werewolf_pack',
      'me_choose_prompt_minion',
      'me_choose_prompt_mason',
      'me_choose_doppelganger_minion_followup',
    ];

    /// The teams told at the moment the Insomniac's face is held: game 8's
    /// window 1, whose outlines are held against hers.
    final sameMoment = teams.where(
      (name) => name.startsWith('me_choose_prompt'),
    );

    testWidgets('one card per teammate, the end board\'s own, with their name '
        'and the team\'s role; the role\'s own name small under them; as tall '
        'as a sleeper\'s face, within a line', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final type = SkinId.fallback.skin.typography;
      final sleeper = await heightOf(
        tester,
        faceOf('me_choose_prompt_insomniac'),
      );
      for (final name in teams) {
        final face = faceOf(name);
        final page = face.pages.first;
        final team = page.told!;
        final height = await heightOf(tester, face);
        final drawn = [
          for (final element in cards().evaluate()) element.widget as BoardCard,
        ];
        expect(
          [for (final card in drawn) card.name],
          team.names,
          reason: '$name: one card per teammate, in the server\'s order',
        );
        for (final card in drawn) {
          expect(card.role, team.role, reason: name);
          expect(card.strip, team.role.displayName, reason: name);
          expect(card.picture, isNull, reason: '$name: the role\'s portrait');
        }
        Finder inFace(String text) => find.descendant(
          of: find.byType(HeldFace),
          matching: find.text(text),
        );
        expect(inFace(team.label), findsOneWidget, reason: name);
        final own = inFace(page.name!).evaluate().where(
          (e) => find
              .ancestor(
                of: find.byWidget(e.widget),
                matching: find.byType(BoardCard),
              )
              .evaluate()
              .isEmpty,
        );
        expect(
          own,
          hasLength(1),
          reason: '$name: the role named once, its own',
        );
        expect(
          (own.single.widget as Text).style?.fontSize,
          lessThan(type.heroRole.fontSize!),
          reason: '$name: the role is known; the team leads',
        );
        expect(truncatedText(tester), isEmpty, reason: name);
        if (!sameMoment.contains(name)) continue;
        expect(
          (height - sleeper).abs(),
          lessThanOrEqualTo(type.body.fontSize! * type.body.height! + Space.sm),
          reason: '$name: the face\'s outline tells no role',
        );
      }
    });

    testWidgets('two teammates with the same name are two cards, not one', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var pairs = 0;
      for (final name in teams) {
        final face = faceOf(
          name,
          rename: const {
            'Ben': 'Sam',
            'Cleo': 'Sam',
            'Esme': 'Sam',
            'Fin': 'Sam',
            'Ida': 'Sam',
          },
        );
        final team = face.pages.first.told!;
        if (team.names.length > 1) pairs++;
        await heightOf(tester, face);
        final drawn = cards().evaluate().length;
        expect(
          drawn,
          team.names.length,
          reason:
              '$name: a team of ${team.names.length} names drew $drawn cards: '
              'a name is not a key. Fix: lay the cards out from team.names as '
              'a list (held_face_team.dart)',
        );
      }
      expect(pairs, greaterThan(0), reason: 'a team of two shares a name');
    });

    testWidgets('nobody to show: no card, "Only you" or "No one" in their '
        'place', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (face, word) in [
        (faceOf('me_choose_prompt_werewolf_lone'), NightCopy.onlyYou),
        (nobodyOf('me_choose_prompt_mason'), NightCopy.onlyYou),
        (nobodyOf('me_choose_prompt_minion'), NightCopy.noOne),
      ]) {
        await heightOf(tester, face);
        expect(cards(), findsNothing, reason: word);
        expect(
          find.descendant(of: find.byType(HeldFace), matching: find.text(word)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(HeldFace),
            matching: find.text(face.pages.first.told!.label),
          ),
          findsOneWidget,
        );
        expect(truncatedText(tester), isEmpty, reason: word);
      }
    });

    testWidgets('no teammate\'s name is cut or set under the reading floor, '
        'long names, on every sweep phone and text size', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const long = {
        'Cleo': 'Philippa Ravenscroft',
        'Ida': 'Bartholomew Longname',
        'Fin': 'Wilhelmina Thornbury',
        'Esme': 'Constantina Bellweth',
      };
      for (final screen in sweepSizes) {
        tester.view.physicalSize = screen;
        for (final text in sweepScales) {
          for (final name in teams) {
            final face = faceOf(name, rename: long);
            await heightOf(tester, face, screen: screen, text: text);
            final at = '$name at ${sizeLabel(screen)} x$text';
            expect(truncatedText(tester), isEmpty, reason: at);
            final team = face.pages.first.told!;
            expect(cards(), findsNWidgets(team.names.length), reason: at);
            for (final teammate in team.names) {
              final drawn = find.descendant(
                of: cards(),
                matching: find.text(teammate),
              );
              expect(drawn, findsOneWidget, reason: '$at: $teammate whole');
              final paragraph = tester.renderObject<RenderParagraph>(drawn);
              final size = paragraph.text.style!.fontSize!;
              expect(
                paragraph.textScaler.scale(size),
                greaterThanOrEqualTo(ReadingFloor.act - 0.01),
                reason: '$at: $teammate read at the floor',
              );
              final card = tester.getSize(
                find.ancestor(of: drawn, matching: find.byType(BoardCard)),
              );
              final whole = TextPainter(
                text: paragraph.text,
                textDirection: TextDirection.ltr,
                textScaler: paragraph.textScaler,
              )..layout();
              expect(
                whole.width,
                lessThanOrEqualTo(paragraph.constraints.maxWidth + 0.5),
                reason: '$at: $teammate fits its line',
              );
              expect(
                paragraph.constraints.maxWidth,
                lessThanOrEqualTo(card.width),
                reason: '$at: $teammate inside its card',
              );
              whole.dispose();
            }
          }
        }
      }
    });
  });
}
