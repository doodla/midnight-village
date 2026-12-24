import 'dart:math' as math;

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
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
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

    Finder cards() => find.descendant(
      of: find.byType(HeldFace),
      matching: find.byType(BoardCard),
    );

    List<BoardCard> cardsDrawn() => [
      for (final element in cards().evaluate()) element.widget as BoardCard,
    ];

    Finder inFace(String text) =>
        find.descendant(of: find.byType(HeldFace), matching: find.text(text));

    /// The names over the cards of [page]'s face, in order: the team, "You"
    /// first where the viewer is one of it, else her own card last.
    List<String> namesOn(FacePage page) {
      final team = page.told!;
      return [
        if (team.withYou) NightCopy.you,
        ...team.names,
        if (!team.withYou) NightCopy.you,
      ];
    }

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

    testWidgets('the team\'s word once, then one end-board card each, all '
        'alike: "You" first where the viewer is one of them; the Minion\'s own '
        'is small under her Werewolves, marked "You" the same way; no role is '
        'said twice', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final MapEntry(key: name, value: face) in everyTeam().entries) {
        final page = face.pages.single;
        final team = page.told!;
        await heightOf(tester, face);
        final drawn = cardsDrawn();
        expect(
          [for (final card in drawn) card.name],
          namesOn(page),
          reason: name,
        );
        expect(inFace(team.heading), findsOneWidget, reason: name);
        final own = team.withYou ? null : drawn.removeLast();
        for (final card in drawn) {
          expect(card.role, team.role, reason: name);
          expect(card.strip, isEmpty, reason: '$name: the word above says it');
          expect(card.size.height, drawn.first.size.height, reason: name);
          expect(card.portraitWidth, drawn.first.portraitWidth, reason: name);
          expect(
            (card.picture! as ArtPicture).image,
            tester.element(cards().first).roleArt(team.role),
            reason: '$name: the role\'s portrait',
          );
        }
        if (own != null) {
          expect(own.role, RoleId.minion, reason: name);
          expect(own.strip, RoleId.minion.displayName, reason: name);
          expect(own.portraitWidth, greaterThan(0), reason: name);
          for (final card in drawn) {
            expect(own.size.height, lessThan(card.size.height), reason: name);
          }
        }
        expect(
          inFace(RoleId.minion.displayName),
          own == null ? findsNothing : findsOneWidget,
          reason: name,
        );
        for (final role in [RoleId.werewolf, RoleId.mason]) {
          expect(inFace(role.displayName), findsNothing, reason: name);
        }
        expect(truncatedText(tester), isEmpty, reason: name);
      }
    });

    testWidgets('the paper is as tall as what is on it: nothing blank over, '
        'between or under the words and the cards', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final screen in sweepSizes) {
        tester.view.physicalSize = screen;
        for (final (text, room, MapEntry(key: name, value: face)) in [
          for (final text in sweepScales)
            // 0.6: what the board leaves under its title on a short phone.
            for (final room in [0.8, 0.6]) ...[
              for (final team in everyTeam().entries) (text, room, team),
              for (final team in everyTeam(rename: longNames).entries)
                (text, room, team),
            ],
        ]) {
          await heightOf(tester, face, screen: screen, text: text, room: room);
          final paper = tester.getRect(find.byType(HeldFace));
          final drawn = [
            for (final e
                in find
                    .descendant(
                      of: find.byType(HeldFace),
                      matching: find.byWidgetPredicate(
                        (w) => w is BoardCard || w is RichText,
                      ),
                    )
                    .evaluate())
              tester.getRect(find.byElementPredicate((at) => at == e)),
          ]..sort((a, b) => a.top.compareTo(b.top));
          final own = face.pages.single.told!.withYou
              ? null
              : tester.getRect(cards().last).top;
          var end = paper.top;
          for (final part in [
            ...drawn,
            Rect.fromLTRB(0, paper.bottom, 0, paper.bottom),
          ]) {
            expect(
              part.top - end,
              lessThanOrEqualTo(
                (part.top == own
                        ? HeldFace.ownCardGap
                        : HeldFace.padding.bottom) +
                    1,
              ),
              reason:
                  '$name at ${sizeLabel(screen)} x$text: blank paper at $end',
            );
            end = math.max(end, part.bottom);
          }
        }
      }
    });

    testWidgets('the Minion\'s own card stands clearly apart from what is over '
        'it: twice the gap between her Werewolves', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const minion = 'me_choose_prompt_minion';
      const screen = Size(412, 915);
      tester.view.physicalSize = screen;
      await heightOf(
        tester,
        faceOf(minion, rename: longNames, team: withDoppelganger),
      );
      // Straight, as they are laid out (a card's tilt is drawn, not laid).
      Rect laid(int i) {
        final box = tester.renderObject<RenderBox>(
          find
              .descendant(
                of: cards().at(i),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        final size = box.size;
        return Rect.fromCenter(
          center: box.localToGlobal(size.center(Offset.zero)),
          width: size.width,
          height: size.height,
        );
      }

      final all = [for (var i = 0; i < 4; i++) laid(i)];
      final between = [
        for (final (i, card) in all.indexed)
          if (i > 0 && card.top >= all[i - 1].bottom)
            card.top - all[i - 1].bottom,
      ];
      expect(between.length, greaterThan(1), reason: 'rows of Werewolves');
      expect(between.last, moreOrLessEquals(Space.xl, epsilon: 0.5));
      for (final gap in between.take(between.length - 1)) {
        expect(gap * 2, lessThanOrEqualTo(between.last + 0.5));
      }

      await heightOf(tester, nobodyOf(minion));
      expect(
        laid(0).top - tester.getRect(inFace(NightCopy.noWerewolves)).bottom,
        moreOrLessEquals(Space.xl, epsilon: 0.5),
      );
    });

    testWidgets('a long name\'s picture takes its card\'s width, or as much as '
        'keeps the face whole, whichever Werewolf the game draws', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Brow to chin, as shares of the picture's height.
      const faces = {
        WerewolfPortrait.lunge: (0.2, 0.57),
        WerewolfPortrait.stare: (0.4, 0.8),
        WerewolfPortrait.snarl: (0.47, 0.88),
      };
      for (final MapEntry(key: wolf, value: werewolf) in faces.entries) {
        for (final screen in const [Size(360, 780), Size(412, 915)]) {
          tester.view.physicalSize = screen;
          for (final MapEntry(key: name, value: face) in {
            ...everyTeam(),
            ...everyTeam(
              rename: longNames,
            ).map((k, v) => MapEntry('$k long', v)),
          }.entries) {
            await heightOf(tester, face, screen: screen, wolf: wolf);
            final team = face.pages.single.told!;
            final drawn = cardsDrawn();
            if (!team.withYou) drawn.removeLast();
            for (final card in drawn) {
              final at =
                  '$name, ${wolf.name}, ${card.name} ${sizeLabel(screen)}';
              final window = card.window!;
              final inner = card.size.width - 2 * BoardCard.inset;
              expect(window.width, lessThanOrEqualTo(inner + 0.01), reason: at);
              expect(
                window.width >= inner - 0.01 || window.aspectRatio >= 1.79,
                isTrue,
                reason: '$at: $window in $inner',
              );
              final picture = card.picture! as ArtPicture;
              final seen =
                  picture.image.pixels.aspectRatio / window.aspectRatio;
              final from = (1 - seen) * (picture.focus!.y + 1) / 2;
              final (brow, chin) = team.role == RoleId.mason
                  ? (0.18, 0.47)
                  : werewolf;
              expect(from, lessThanOrEqualTo(brow), reason: at);
              expect(from + seen, greaterThanOrEqualTo(chin), reason: at);
            }
          }
        }
      }
    });

    testWidgets(
      'where room runs out the Minion\'s picture goes first, her card '
      'its words; never while the Werewolves are only names',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var wordsOnly = 0;
        for (final screen in sweepSizes) {
          tester.view.physicalSize = screen;
          for (final text in sweepScales) {
            for (final room in [0.8, 0.7, 0.6, 0.5]) {
              for (final team in [
                (List<String> told) => told,
                withDoppelganger,
              ]) {
                await heightOf(
                  tester,
                  faceOf(
                    'me_choose_prompt_minion',
                    rename: longNames,
                    team: team,
                  ),
                  screen: screen,
                  text: text,
                  room: room,
                );
                final drawn = cardsDrawn();
                final own = drawn.removeLast();
                final at = '${sizeLabel(screen)} x$text in $room';
                expect(own.strip, RoleId.minion.displayName, reason: at);
                if (own.portraitWidth > 0) {
                  expect(drawn.first.portraitWidth, greaterThan(0), reason: at);
                } else if (drawn.first.portraitWidth > 0) {
                  wordsOnly++;
                }
              }
            }
          }
        }
        expect(wordsOnly, greaterThan(0), reason: 'her picture went first');
      },
    );

    testWidgets(
      'a lone Werewolf\'s card is the lone Mason\'s: the team\'s word, '
      'her card, "Only you", at the same sizes; the board says what to do',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        double size(String text) => tester
            .widget<RichText>(
              find.descendant(
                of: inFace(text),
                matching: find.byType(RichText),
              ),
            )
            .text
            .style!
            .fontSize!;
        final werewolf = faceOf('me_choose_prompt_werewolf_lone');
        final mason = nobodyOf('me_choose_prompt_mason');
        for (final screen in sweepSizes) {
          tester.view.physicalSize = screen;
          for (final text in sweepScales) {
            final at = '${sizeLabel(screen)} x$text';
            final drawn = [
              for (final (face, word) in [
                (werewolf, NightCopy.werewolves),
                (mason, NightCopy.masons),
              ])
                (
                  await heightOf(tester, face, screen: screen, text: text),
                  cardsDrawn().single.portraitWidth,
                  size(word),
                  size(NightCopy.onlyYou),
                  find
                      .descendant(
                        of: find.byType(HeldFace),
                        matching: find.byType(RichText),
                      )
                      .evaluate()
                      .length,
                ),
            ];
            expect(drawn.first, drawn.last, reason: at);
            expect(truncatedText(tester), isEmpty, reason: at);
          }
        }
      },
    );

    testWidgets('a screen reader hears the team and who is in it, once '
        'each', (tester) async {
      const heard = {
        'me_choose_prompt_werewolf_pack': 'Werewolves: You, Ida.',
        'me_choose_prompt_mason': 'Masons: You, Fin.',
        'me_choose_prompt_mason, nobody': 'Masons: Only you.',
        'me_choose_prompt_minion': 'Werewolves: Cleo, Ida. You. Minion',
        'me_choose_prompt_minion, nobody': 'No Werewolves. You. Minion',
        'me_choose_prompt_werewolf_lone': 'Werewolves: Only you.',
      };
      final faces = everyTeam();
      for (final MapEntry(key: name, value: words) in heard.entries) {
        expect(faces[name]!.pages.single.spoken, words, reason: name);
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
          team.names.length + 1,
          reason:
              '$name: "You" and ${team.names.length} names drew $drawn cards: '
              'a name is not a key. Fix: lay the cards out from team.names as '
              'a list (held_face_team.dart)',
        );
      }
      expect(pairs, greaterThan(0), reason: 'a team of two shares a name');
    });

    testWidgets(
      'nobody else: the viewer\'s own card alone, "Only you" under it; a '
      'Minion with no Werewolves reads that in one line over hers',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final (face, words) in [
          (
            faceOf('me_choose_prompt_werewolf_lone'),
            [NightCopy.werewolves, NightCopy.onlyYou],
          ),
          (
            nobodyOf('me_choose_prompt_mason'),
            [NightCopy.masons, NightCopy.onlyYou],
          ),
          (nobodyOf('me_choose_prompt_minion'), [NightCopy.noWerewolves]),
        ]) {
          await heightOf(tester, face);
          expect(cardsDrawn().single.name, NightCopy.you, reason: '$words');
          for (final word in words) {
            expect(inFace(word), findsOneWidget, reason: word);
          }
          expect(truncatedText(tester), isEmpty, reason: '$words');
        }
        expect(inFace(NightCopy.werewolves), findsNothing);
        expect(inFace(NightCopy.noOne), findsNothing);
      },
    );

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
            final names = namesOn(face.pages.first);
            expect(cards(), findsNWidgets(names.length), reason: at);
            for (final teammate in names) {
              final drawn = find.descendant(
                of: cards(),
                matching: find.text(teammate),
              );
              expect(drawn, findsOneWidget, reason: '$at: $teammate whole');
              final paragraph = tester.renderObject<RenderParagraph>(drawn);
              final size = paragraph.text.style!.fontSize!;
              expect(
                paragraph.textScaler.scale(size) * _scale(tester),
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
