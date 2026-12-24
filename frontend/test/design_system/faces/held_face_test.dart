import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/faces/step_pictures.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';

import '../../helpers/component_sheet.dart' show holdDown;
import '../../helpers/pump_skinned.dart';
import '../../helpers/screen_sweep.dart'
    show sizeLabel, sweepScales, sweepSizes;
import '../../helpers/sheet/sheet_data.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/truncated_text.dart';

// A face is the role card (S04). On 04 it fills the face-down card's frame, and
// comes down over the button and the tags where they leave that frame low. On
// every phone and text size it is measured held, on the real screen: the
// portrait is a whole face, the type steps down before the card is set
// smaller, and nothing is cut. Drawn over a screen, a role's card is one height
// for every role; any other face is as tall as its words and portrait need.

Finder _inFace(Finder what) =>
    find.descendant(of: find.byType(HeldFace), matching: what);

/// How much smaller than it is laid out [drawn] is drawn: 1 when it fits.
double _setAt(WidgetTester tester, Finder drawn) =>
    tester.getRect(drawn).height /
    tester.renderObject<RenderBox>(drawn).size.height;

/// The size [text] is read at, on the phone.
double _readAt(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(text);
  return paragraph.textScaler.scale(paragraph.text.style!.fontSize!) *
      _setAt(tester, text);
}

/// The smallest of the card's lines (its body type, not the name or the
/// tag), as drawn after any setting smaller.
double _linesDrawnAt(WidgetTester tester) {
  final type = SkinId.fallback.skin.typography;
  final body = {type.body.fontSize, type.bodyLarge.fontSize};
  return [
    for (final element in _inFace(find.byType(RichText)).evaluate())
      if (body.contains((element.widget as RichText).text.style?.fontSize))
        _readAt(tester, find.byElementPredicate((one) => one == element)),
  ].reduce(math.min);
}

/// The player's own card on a role's card, its art whole: where it is drawn.
Rect _portrait(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: _inFace(find.byType(StepCard)).first,
        matching: find.byType(ClipRRect),
      )
      .first,
);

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

/// The least a role's own art is drawn at, across, on any phone.
const _leastArt = 56.0;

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
          _portrait(tester).width,
          greaterThanOrEqualTo(_leastArt),
          reason: '${role.name}: a face large enough to tell',
        );
        expect(truncatedText(tester), isEmpty, reason: role.name);
        expect(
          _linesDrawnAt(tester),
          greaterThanOrEqualTo((floor ? ReadingFloor.act : 10) - 0.01),
          reason: role.name,
        );
      }
    });
  }

  testWidgets(
    'drawn over a screen, a result is as tall as its words and a '
    'portrait of its own shape, no taller; with less room the portrait gives way',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final face = FaceContent([
        FaceContent.myNight(
          dealt: RoleId.seer,
          saw: NightResult.fromEntry(
            ((recordedMe('me_discussion_choose_seer')['night_results'] as List)
                    .last
                as Map<String, dynamic>),
          ),
        ).pages.first,
      ]);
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
      expect(
        _setAt(tester, _inFace(find.byType(RichText)).first),
        moreOrLessEquals(1),
        reason: 'the portrait gave way, not the words',
      );
    },
  );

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
        for (final card in _inFace(find.byType(StepCard)).evaluate()) {
          if ((card.widget as StepCard).role == null) continue;
          final window = tester.getSize(
            find
                .descendant(
                  of: find.byElementPredicate((one) => one == card),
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
    }
  });

  testWidgets('04\'s art is as large as the room allows: on a tall phone the '
      'player\'s own card is much of the width', (tester) async {
    addTearDown(tester.view.reset);
    for (final (phone, least) in const [
      (Size(412, 915), 0.42),
      (Size(390, 844), 0.42),
      (Size(360, 780), 0.35),
      (Size(360, 640), 0.27),
    ]) {
      final frame = await _frameOf(tester, phone);
      final inner = frame.width - HeldFace.padding.horizontal;
      for (final role in RoleId.values) {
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
        expect(
          tester.getSize(_inFace(find.byType(StepCard)).first).width,
          greaterThanOrEqualTo(inner * least - 0.01),
          reason: '${role.name} on $phone',
        );
      }
    }
  });

  group('a role told its team (#341): a card each beside its own', () {
    FaceContent faceOf(
      String name, {
      Map<String, String> rename = const {},
      List<String> Function(List<String> told)? team,
    }) {
      final me = teamTold(
        recordedMe(name),
        (told) => [for (final n in (team?.call(told) ?? told)) rename[n] ?? n],
      );
      return NightReport.fromMe(me).you(ChoosePrompt.fromMe(me));
    }

    FaceContent nobodyOf(String name) => faceOf(name, team: (_) => const []);

    /// The partners pictured on [face]'s card.
    List<CardPiece> partnersOf(FaceContent face) =>
        face.pages.single.steps!.act.whereType<CardPiece>().toList();

    Future<double> heightOf(
      WidgetTester tester,
      FaceContent face, {
      Size screen = const Size(412, 915),
      double text = 1,
      double room = 0.8,
      WerewolfPortrait? wolf,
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
                maxHeight: screen.height * room,
              ),
              child: WerewolfPortraitScope(
                portrait: wolf,
                child: HeldFace(content: face, page: 0),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getSize(find.byType(HeldFace)).height;
    }

    /// The cards of the partners [face] names, in order.
    List<Element> cardsDrawn(FaceContent face) {
      final partners = partnersOf(face);
      return [
        for (final element in _inFace(find.byType(StepPicture)).evaluate())
          if (partners.any(
            (one) => identical(one, (element.widget as StepPicture).piece),
          ))
            element,
      ];
    }

    Finder inFace(String text) => _inFace(find.text(text));

    const teams = [
      'me_choose_prompt_werewolf_pack',
      'me_choose_prompt_minion',
      'me_choose_prompt_mason',
    ];

    /// Every face a team told at waking gives: each role as recorded, with
    /// the Doppelganger on its team too, and with nobody there (a Werewolf
    /// with nobody is the lone one, by her own prompt).
    Map<String, FaceContent> everyTeam({
      Map<String, String> rename = const {},
    }) => {
      for (final name in teams) ...{
        name: faceOf(name, rename: rename),
        '$name, the Doppelganger too': faceOf(
          name,
          rename: rename,
          team: withDoppelganger,
        ),
        if (name != 'me_choose_prompt_werewolf_pack')
          '$name, nobody': nobodyOf(name),
      },
      'me_choose_prompt_werewolf_lone': faceOf(
        'me_choose_prompt_werewolf_lone',
      ),
    };

    testWidgets('one card for each partner, all alike, the role\'s art whole, '
        'to the right of the player\'s own', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final MapEntry(key: name, value: face) in everyTeam().entries) {
        final partners = partnersOf(face);
        await heightOf(tester, face);
        final drawn = cardsDrawn(face);
        expect(drawn, hasLength(partners.length), reason: name);
        final own = _inFace(find.byType(StepCard)).first;
        expect(tester.widget<StepCard>(own).label, NightCopy.you);
        for (final (i, element) in drawn.indexed) {
          final card = find.byElementPredicate((one) => one == element);
          expect(
            find.descendant(of: card, matching: find.text(partners[i].label)),
            findsOneWidget,
            reason: name,
          );
          expect(partners[i].role, partners.first.role, reason: name);
          expect(
            tester.getTopLeft(card).dx,
            greaterThan(tester.getTopRight(own).dx),
            reason: name,
          );
          expect(
            tester.getSize(card).height,
            tester
                .getSize(find.byElementPredicate((one) => one == drawn.first))
                .height,
            reason: name,
          );
        }
        expect(truncatedText(tester), isEmpty, reason: name);
      }
    });

    testWidgets('one height for every role, told a team or not, whatever the '
        'names: a neighbour learns nothing from it', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final faces = {
        for (final role in RoleId.values) role.name: FaceContent.roleText(role),
        ...everyTeam(),
        for (final MapEntry(:key, :value) in everyTeam(
          rename: longNames,
        ).entries)
          '$key, long names': value,
      };
      for (final screen in sweepSizes) {
        tester.view.physicalSize = screen;
        for (final text in sweepScales) {
          // 0.6: what the board leaves under its title on a short phone.
          for (final room in [0.8, 0.6]) {
            final heights = <String, double>{};
            for (final MapEntry(key: name, value: face) in faces.entries) {
              heights[name] = await heightOf(
                tester,
                face,
                screen: screen,
                text: text,
                room: room,
              );
            }
            expect(
              heights.values.toSet(),
              hasLength(1),
              reason: '${sizeLabel(screen)} x$text in $room: $heights',
            );
          }
        }
      }
    });

    testWidgets('a screen reader hears the team and who is in it, before the '
        'words that say what they are', (tester) async {
      const heard = {
        'me_choose_prompt_werewolf_pack':
            'Tonight. Werewolves: You, Ida. The other Werewolf.',
        'me_choose_prompt_mason': 'Tonight. Masons: You, Fin. The other Mason.',
        'me_choose_prompt_mason, nobody': 'Tonight. Masons: Only you. See who',
        'me_choose_prompt_minion':
            "Tonight. Werewolves: Cleo, Ida. They don't see you.",
        'me_choose_prompt_minion, nobody': 'Tonight. No Werewolves. See who',
        'me_choose_prompt_werewolf_lone':
            'Tonight. Werewolves: Only you. See who',
      };
      final faces = everyTeam();
      for (final MapEntry(key: name, value: words) in heard.entries) {
        expect(faces[name]!.pages.single.spoken, contains(words), reason: name);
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
        final partners = partnersOf(face);
        if (partners.length > 1) pairs++;
        await heightOf(tester, face);
        expect(
          inFace('Sam'),
          findsNWidgets(partners.length),
          reason: '$name: a name is not a key; lay the cards out as a list',
        );
      }
      expect(pairs, greaterThan(0), reason: 'a team of two shares a name');
    });

    testWidgets('nobody else: the words that say so stand where the partners '
        'would, once; only a lone Werewolf has the three center cards beside '
        'them', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (name, word, center) in [
        ('me_choose_prompt_werewolf_lone', NightCopy.onlyYou, 3),
        ('me_choose_prompt_mason, nobody', NightCopy.onlyYou, 0),
        ('me_choose_prompt_minion, nobody', NightCopy.noWerewolves, 0),
      ]) {
        final face = everyTeam()[name]!;
        await heightOf(tester, face);
        expect(partnersOf(face), isEmpty, reason: name);
        expect(inFace(word), findsOneWidget, reason: name);
        final three = [
          for (final element in _inFace(find.byType(StepCard)).evaluate())
            if ((element.widget as StepCard) case StepCard(
              role: null,
              label: null,
            ))
              element,
        ];
        expect(three, hasLength(center), reason: name);
        expect(truncatedText(tester), isEmpty, reason: name);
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
        'Ana': 'Alexandrina Hallward',
      };
      for (final screen in sweepSizes) {
        tester.view.physicalSize = screen;
        for (final text in sweepScales) {
          for (final MapEntry(key: name, value: face) in everyTeam(
            rename: long,
          ).entries) {
            await heightOf(tester, face, screen: screen, text: text);
            final at = '$name at ${sizeLabel(screen)} x$text';
            expect(truncatedText(tester), isEmpty, reason: at);
            for (final CardPiece(label: teammate) in partnersOf(face)) {
              final words = _inFace(find.text(teammate));
              expect(words, findsOneWidget, reason: '$at: $teammate whole');
              final drawn = find.descendant(
                of: words,
                matching: find.byType(RichText),
              );
              expect(
                _readAt(tester, drawn),
                greaterThanOrEqualTo(ReadingFloor.act - 0.01),
                reason: '$at: $teammate read at the floor',
              );
              final card = tester.getRect(
                find.ancestor(of: words, matching: find.byType(StepCard)),
              );
              final name = tester.getRect(drawn);
              expect(
                card.contains(name.topLeft) && card.contains(name.bottomRight),
                isTrue,
                reason: '$at: $teammate inside its card',
              );
            }
          }
        }
      }
    });
  });
}
