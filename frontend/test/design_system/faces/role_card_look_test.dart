import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/step_pictures.dart';
import 'package:midnight_village/design_system/layout/set_words.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';

import '../../helpers/pump_skinned.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/truncated_text.dart';

// How a role's card looks beside the other roles' on one phone: one name size,
// a swap in one row, the Hunter's two small cards apart; and what is ready
// before a finger comes down.

/// The held card of 04 on a 360 x 560 and on a 411 x 844 phone.
const _cards = [Size(312, 430), Size(363, 540)];

Finder _inFace(Finder what) =>
    find.descendant(of: find.byType(HeldFace), matching: what);

Future<void> _pumpRole(WidgetTester tester, RoleId role, Size card) async {
  await pumpSkinned(
    tester,
    Center(
      child: SizedBox.fromSize(
        size: card,
        child: HeldFace(
          content: FaceContent.roleText(role),
          page: 0,
          fill: true,
        ),
      ),
    ),
  );
  await tester.pump();
}

double _nameSize(WidgetTester tester, RoleId role) {
  final name = _inFace(find.text(role.displayName));
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: name, matching: find.byType(RichText)),
  );
  return paragraph.textScaler.scale(paragraph.text.style!.fontSize!) *
      tester.getRect(name).height /
      paragraph.size.height;
}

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

void main() {
  for (final card in _cards) {
    testWidgets('$card: every short name is one size, and none is larger', (
      tester,
    ) async {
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

    testWidgets('$card: the Hunter\'s two small cards are apart, the ribbon '
        'on the lower one too', (tester) async {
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

    testWidgets('$card: the Troublemaker\'s two cards are in one row, the '
        'swap between them', (tester) async {
      await _pumpRole(tester, RoleId.troublemaker, card);
      final small = _inFace(find.byType(StepCard));
      final left = tester.getRect(small.at(1));
      final right = tester.getRect(small.at(2));
      expect(left.top, right.top);
      expect(right.left, greaterThan(left.right));
    });
  }

  for (final phone in const [Size(360, 560), Size(411, 844)]) {
    testWidgets('04 on $phone: nothing of the card is measured in the frame '
        'the finger opens it in', (tester) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shell = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      await shell.settle(tester);
      final (measured, _) = await _held(tester, find.byType(FaceDownCard), 0.5);
      expect(measured, isEmpty);
      await shell.close(tester);
    });

    testWidgets('06 on $phone: every role\'s card is one height wherever the '
        'finger is, and nothing of it is measured under the finger', (
      tester,
    ) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final places = <Rect>{};
      for (final sample in const [
        'me_choose_prompt_villager',
        'me_choose_prompt_minion',
        'me_choose_prompt_mason',
        'me_choose_prompt_werewolf_pack',
      ]) {
        final shell = await ShellSetup.pump(tester, recordedMe(sample));
        await shell.settle(tester);
        for (final at in const [0.2, 0.5, 0.9]) {
          final (measured, face) = await _held(tester, _you, at);
          expect(measured, isEmpty, reason: '$sample at $at');
          places.add(face);
        }
        await shell.close(tester);
      }
      expect(places, hasLength(1));
    });
  }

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
