import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/role_steps_card.dart';
import 'package:midnight_village/design_system/faces/step_pictures.dart';
import 'package:midnight_village/design_system/layout/set_words.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/role_sheet_body.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/sheet_scaffold.dart';
import 'package:midnight_village/design_system/layout/space.dart';

import '../../helpers/fit_checks.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/truncated_text.dart';

// How a role's card looks beside the other roles' on one phone: one size for
// the name and one for the text, a swap in one row, the Hunter's two small
// cards apart, a long name beside its art; the role sheet whole; a card too
// tall for its room; and what is ready before a finger comes down.

/// Phones, and the held card of 04 on each.
final _cards = {
  Size(360, 560): Size(320, 440),
  Size(375, 553): Size(335, 440),
  Size(411, 844): Size(371, 560),
};

void _phone(WidgetTester tester, Size phone) {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void _textSize(WidgetTester tester, double text) {
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Finder _inFace(Finder what) =>
    find.descendant(of: find.byType(HeldFace), matching: what);

Future<void> _pumpRole(WidgetTester tester, RoleId role, Size card) =>
    _pumpFace(tester, FaceContent.roleText(role), card);

Future<void> _pumpFace(
  WidgetTester tester,
  FaceContent content,
  Size card,
) async {
  await pumpSkinned(
    tester,
    Center(
      child: SizedBox.fromSize(
        size: card,
        child: HeldFace(content: content, page: 0, fill: true),
      ),
    ),
  );
  await tester.pump();
}

double _readAt(WidgetTester tester, Finder words) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: words, matching: find.byType(RichText)),
  );
  return paragraph.textScaler.scale(paragraph.text.style!.fontSize!) *
      tester.getRect(words).height /
      paragraph.size.height;
}

double _nameSize(WidgetTester tester, RoleId role) =>
    _readAt(tester, _inFace(find.text(role.displayName)));

final _you = find.ancestor(
  of: find.text(NightCopy.you),
  matching: find.byType(FaceDownCard),
);

/// Holds [cover] at [at] of its height; what had to be measured for a role's
/// card, and where it came.
Future<(List<Object>, Rect)> _held(
  WidgetTester tester,
  Finder cover,
  double at,
) async {
  final measured = <Object>[];
  KeptMeasures.onMeasure = measured.add;
  addTearDown(() => KeptMeasures.onMeasure = null);
  final box = tester.getRect(cover.first);
  final finger = await tester.startGesture(
    Offset(box.center.dx, box.top + box.height * at),
  );
  await tester.pump(HoldToReveal.holdDelay);
  await tester.pump(HoldToReveal.flip);
  final face = tester.getRect(find.byType(HeldFace));
  KeptMeasures.onMeasure = null;
  await finger.up();
  await tester.pump(HoldToReveal.flip);
  await tester.pump(HoldToReveal.flip);
  return (measured, face);
}

/// The words of the questions [asked]; a question of another kind as it is.
List<Object> _wordsOf(List<Object> asked) => [
  for (final one in asked)
    if (one case (final SetWords words, _)) words.span.toPlainText() else one,
];

void main() {
  // Each test begins with nothing measured, whatever ran before it.
  setUp(KeptMeasures.clear);

  for (final MapEntry(key: phone, value: card) in _cards.entries) {
    for (final text in const [1.0, 1.6, 2.0]) {
      testWidgets('$phone x$text: one text size for every role, never under '
          'the reading floor, no word broken', (tester) async {
        _phone(tester, phone);
        _textSize(tester, text);
        final headings = <String>{};
        final lines = <String>{};
        for (final role in RoleId.values) {
          await _pumpRole(tester, role, card);
          final steps = RoleText.of(role);
          final heading = _readAt(
            tester,
            _inFace(find.text(steps.morning.label!)),
          );
          final line = _readAt(
            tester,
            _inFace(find.text(steps.morning.lines.first)),
          );
          headings.add(heading.toStringAsFixed(2));
          lines.add(line.toStringAsFixed(2));
          expect(
            line,
            greaterThanOrEqualTo(ReadingFloor.act - 0.01),
            reason: role.name,
          );
          expect(_nameSize(tester, role), greaterThan(heading));
          expect(brokenWords(tester), isEmpty, reason: role.name);
          expect(truncatedText(tester), isEmpty, reason: role.name);
        }
        expect(headings, hasLength(1));
        expect(lines, hasLength(1));
      });
    }

    testWidgets('$phone: "You sleep." is clearly smaller than the role\'s '
        'name', (tester) async {
      _phone(tester, phone);
      await _pumpRole(tester, RoleId.villager, card);
      final sleep = _readAt(tester, _inFace(find.text(RoleCopy.sleep)));
      final heading = _readAt(tester, _inFace(find.text(RoleCopy.tonight)));
      expect(sleep, greaterThan(heading));
      expect(
        _nameSize(tester, RoleId.villager),
        greaterThanOrEqualTo(1.2 * sleep - 0.01),
      );
    });

    testWidgets('$phone: a win row\'s small card is level with its heading', (
      tester,
    ) async {
      _phone(tester, phone);
      for (final role in RoleId.values) {
        await _pumpRole(tester, role, card);
        final wins = RoleText.of(role).wins.label!;
        expect(
          tester.getRect(_inFace(find.byType(StepCard)).last).top,
          closeTo(tester.getRect(_inFace(find.text(wins))).top, 1),
          reason: role.name,
        );
      }
    });

    testWidgets('$phone: a partner\'s long name stands beside its art, a '
        'short one over it', (tester) async {
      _phone(tester, phone);
      for (final (names, beside) in const [
        (['Christopherina Woods', 'Bartholomew Longname'], true),
        (['Maximilian', 'Clementine', 'Bernadette'], true),
        (['Bartholomew Longname'], true),
        (['Ida', 'Cleo'], false),
      ]) {
        await _pumpFace(
          tester,
          FaceContent([
            FacePage.role(
              FaceTeam.minion(names).steps(RoleText.of(RoleId.minion)),
            ),
          ]),
          card,
        );
        expect(brokenWords(tester), isEmpty);
        expect(truncatedText(tester), isEmpty);
        for (final name in names) {
          final words = _inFace(find.text(name));
          final art = find.descendant(
            of: find.ancestor(of: words, matching: find.byType(StepCard)),
            matching: find.byType(ArtPicture),
          );
          expect(
            tester.getRect(words).left >= tester.getRect(art).right,
            beside,
            reason: name,
          );
          expect(
            _readAt(tester, words),
            greaterThanOrEqualTo(ReadingFloor.act - 0.01),
          );
        }
      }
    });

    testWidgets('$phone: every role\'s sheet is whole at normal text, its '
        'name the held card\'s size; large text slides', (tester) async {
      _phone(tester, phone);
      Future<double> left(RoleId role) async {
        await pumpSkinned(
          tester,
          Align(
            alignment: Alignment.bottomCenter,
            child: SheetScaffold.sized(
              actions: [
                const Spacer(),
                SheetClose(label: RoleSheetCopy.close, onPressed: () {}),
              ],
              builder: (room) => RoleSheetBody(role, inGame: null, room: room),
            ),
          ),
        );
        await tester.pump();
        return tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .maxScrollExtent;
      }

      for (final role in RoleId.values) {
        await _pumpRole(tester, role, card);
        final held = _nameSize(tester, role);
        expect(await left(role), 0, reason: role.name);
        expect(
          _readAt(
            tester,
            find.descendant(
              of: find.byType(RoleSheetBody),
              matching: find.text(role.displayName),
            ),
          ),
          closeTo(held, 0.5),
          reason: role.name,
        );
      }
      if (phone.height > 600) return;
      _textSize(tester, 2);
      expect(await left(RoleId.minion), greaterThan(0));
    });

    testWidgets('$phone: every short name is one size, and none is larger', (
      tester,
    ) async {
      _phone(tester, phone);
      final sizes = <RoleId, double>{};
      for (final role in RoleId.values) {
        await _pumpRole(tester, role, card);
        sizes[role] = _nameSize(tester, role);
        expect(truncatedText(tester), isEmpty, reason: role.name);
      }
      final short = {
        for (final role in RoleId.values)
          if (role.displayName.length <= 9) sizes[role]!.toStringAsFixed(2),
      };
      expect(short, hasLength(1), reason: '$sizes');
      expect(
        sizes.values.reduce(math.max),
        closeTo(sizes[RoleId.seer]!, 0.01),
        reason: '$sizes',
      );
    });

    testWidgets('$phone: the Hunter\'s two small cards are apart, the ribbon '
        'on the lower one too', (tester) async {
      _phone(tester, phone);
      await _pumpRole(tester, RoleId.hunter, card);
      final small = _inFace(find.byType(StepCard));
      expect(small, findsNWidgets(3));
      final ribbon = find.descendant(
        of: small.at(2),
        matching: find.byType(DeathRibbon),
      );
      expect(
        tester.getRect(ribbon).top - tester.getRect(small.at(1)).bottom,
        greaterThanOrEqualTo(4),
      );
    });

    testWidgets('$phone: the Troublemaker\'s two cards are in one row, the '
        'swap between them', (tester) async {
      _phone(tester, phone);
      await _pumpRole(tester, RoleId.troublemaker, card);
      final small = _inFace(find.byType(StepCard));
      final left = tester.getRect(small.at(1));
      final right = tester.getRect(small.at(2));
      expect(left.top, right.top);
      expect(right.left, greaterThan(left.right));
    });
  }

  for (final phone in _cards.keys) {
    testWidgets('04 on $phone: nothing of the card is measured in the frame '
        'the finger opens it in', (tester) async {
      _phone(tester, phone);
      final shell = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      await shell.settle(tester);
      final (measured, _) = await _held(tester, find.byType(FaceDownCard), 0.5);
      // The team's chip, one word; and the button the look has just unlocked,
      // with the room its check and its count keep.
      expect(
        _wordsOf(measured),
        unorderedEquals([
          CardCopy.ready,
          CardCopy.ready,
          CommonCopy.progress.fill({'d': 0, 'n': 5}),
          'Village',
        ]),
      );
      await shell.close(tester);
    });

    testWidgets('06 on $phone: every role\'s card is one height wherever the '
        'finger is, and nothing of it is measured under the finger', (
      tester,
    ) async {
      _phone(tester, phone);
      final places = <Rect>{};
      // The team's chip alone is set out as it is drawn: once a team.
      final chips = <Object>[];
      var buttonSet = false;
      const sleepers = ['me_choose_prompt_villager'];
      final teams = {for (final role in RoleId.values) RoleText.of(role).tag};
      for (final sample in const [
        'me_choose_prompt_villager',
        'me_choose_prompt_minion',
        'me_choose_prompt_mason',
        'me_choose_prompt_werewolf_pack',
        'me_choose_prompt_werewolf_lone',
        'me_choose_prompt_insomniac',
        'me_choose_doppelganger_minion_followup',
      ]) {
        final shell = await ShellSetup.pump(tester, recordedMe(sample));
        await shell.settle(tester);
        for (final at in const [0.2, 0.5, 0.9]) {
          final (measured, face) = await _held(tester, _you, at);
          // A sleeper's button says "Nothing to do" from their first look on:
          // set out then, beside the card, and never again.
          final words = _wordsOf(measured);
          final button = words.where((one) => one == NightCopy.nothingToDo);
          final looks = at == 0.2 && sleepers.contains(sample);
          expect(
            button,
            looks && !buttonSet ? isNotEmpty : isEmpty,
            reason: '$sample at $at',
          );
          buttonSet = buttonSet || looks;
          final ofCard = [
            ...words.where((one) => one != NightCopy.nothingToDo),
          ];
          expect(
            ofCard,
            anyOf(isEmpty, [isIn(teams)]),
            reason: '$sample at $at',
          );
          chips.addAll(ofCard);
          places.add(face);
        }
        await shell.close(tester);
      }
      expect(places, hasLength(1));
      expect(chips, unorderedEquals(chips.toSet()));
    });
  }

  testWidgets('390x844 x1.6, held on 04: every role has the text size the '
      'phone asks for, and the Minion alone slides', (tester) async {
    _phone(tester, const Size(390, 844));
    _textSize(tester, 1.6);
    for (final role in RoleId.values) {
      await _pumpRole(tester, role, const Size(342, 682));
      final words = _inFace(find.text(RoleText.of(role).morning.lines.first));
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: words, matching: find.byType(RichText)),
      );
      expect(paragraph.textScaler.scale(1), 1.6, reason: role.name);
      final slides = tester
          .stateList<ScrollableState>(_inFace(find.byType(Scrollable)))
          .any((one) => one.position.maxScrollExtent > 0);
      expect(slides, role == RoleId.minion, reason: role.name);
    }
  });

  for (final text in const [1.0, 1.6]) {
    testWidgets('360x640 x$text: one long name leaves the card its height and '
        'its words beside the portrait', (tester) async {
      _phone(tester, const Size(360, 640));
      _textSize(tester, text);
      Future<Size> tall(FaceTeam team, RoleId role) async {
        await pumpSkinned(
          tester,
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320, maxHeight: 440),
              child: HeldFace(
                content: FaceContent([
                  FacePage.role(team.steps(RoleText.of(role))),
                ]),
                page: 0,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(truncatedText(tester), isEmpty);
        return tester.getSize(find.byType(HeldFace));
      }

      final short = await tall(
        const FaceTeam.werewolves(['Ida']),
        RoleId.werewolf,
      );
      for (final (team, role) in const [
        (FaceTeam.werewolves(['Bartholomew Longname']), RoleId.werewolf),
        (FaceTeam.masons(['Wilhelmina Thornbury']), RoleId.mason),
      ]) {
        expect(await tall(team, role), short);
        final own = find.ancestor(
          of: _inFace(find.text(NightCopy.you)).first,
          matching: find.byType(StepCard),
        );
        expect(
          tester.getRect(_inFace(find.text(RoleCopy.tonight))).left,
          greaterThan(tester.getRect(own.first).right),
        );
      }
    });
  }

  testWidgets('320 wide: partners with the longest names stay on the paper, '
      'their names whole', (tester) async {
    _phone(tester, const Size(320, 568));
    for (final (role, names) in const [
      (RoleId.werewolf, ['Christopherina Woods', 'Bartholomew Longname']),
      (
        RoleId.minion,
        ['Christopherina Woods', 'Philippa Ravenscroft', 'Bartholomew L.'],
      ),
    ]) {
      final team = role == RoleId.minion
          ? FaceTeam.minion(names)
          : FaceTeam.werewolves(names);
      await _pumpFace(
        tester,
        FaceContent([FacePage.role(team.steps(RoleText.of(role)))]),
        const Size(272, 420),
      );
      expect(truncatedText(tester), isEmpty);
      expect(brokenWords(tester), isEmpty);
      final right = tester.getRect(find.byType(RoleStepsCard)).right;
      for (final name in names) {
        final card = find.ancestor(
          of: _inFace(find.text(name)),
          matching: find.byType(StepCard),
        );
        expect(tester.getRect(card).right, lessThanOrEqualTo(right + 0.5));
      }
    }
  });

  testWidgets('a card too tall for its room stays at the reading floor, fades '
      'at its foot, and slides with the finger that holds it', (tester) async {
    _phone(tester, const Size(320, 568));
    await pumpSkinned(
      tester,
      HoldToReveal(
        target: CardCopy.headline,
        face: FaceContent.roleText(RoleId.minion),
        inPlace: true,
        cover: const SizedBox(width: 280, height: 330),
      ),
    );
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(HoldToReveal)),
    );
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump(HoldToReveal.flip);
    await tester.pump(HoldToReveal.flip);
    final last = _inFace(
      find.text(RoleText.of(RoleId.minion).morning.lines.last),
    );
    final face = tester.getRect(find.byType(HeldFace));
    expect(
      _readAt(tester, last),
      greaterThanOrEqualTo(ReadingFloor.act - 0.01),
    );
    expect(tester.getRect(last).bottom, greaterThan(face.bottom));
    final fade = _inFace(
      find.descendant(
        of: find.byType(FadingScroll),
        matching: find.byWidgetPredicate(
          (one) =>
              one is DecoratedBox &&
              one.decoration is BoxDecoration &&
              (one.decoration as BoxDecoration).gradient != null,
        ),
      ),
    );
    expect(fade, findsOneWidget);

    await finger.moveBy(const Offset(0, -400));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(face.bottom));
    expect(fade, findsNothing);
    await finger.moveBy(const Offset(0, 400));
    await tester.pump();
    expect(tester.getRect(last).bottom, greaterThan(face.bottom));
    await finger.up();
    await tester.pump(HoldToReveal.flip);
    await tester.pump(HoldToReveal.flip);
  });

  testWidgets('a card nobody has been dealt yet is its cover alone: a finger '
      'opens nothing', (tester) async {
    var shown = false;
    await pumpSkinned(
      tester,
      Center(
        child: HoldToReveal(
          target: CardCopy.headline,
          face: null,
          inPlace: true,
          onRevealChanged: (up) => shown = shown || up,
          cover: const SizedBox(width: 200, height: 300),
        ),
      ),
    );
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(HoldToReveal)),
    );
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump(HoldToReveal.flip);
    expect(find.byType(HeldFace), findsNothing);
    expect(shown, isFalse);
    await finger.up();
    await tester.pump(HoldToReveal.flip);
  });
}
