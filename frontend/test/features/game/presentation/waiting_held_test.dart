// 04 while the card is held: the card has the foot of the screen to itself.
// Ready and every tag are out of sight and take no press for as long as a
// finger is on the card, on every phone and at every table; let go, they are
// back where they were at once. A screen reader's card stays up until it is put
// down, so to it Ready stays a button that can be pressed.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_flip.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/finger.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

/// How much of [at] is painted, by every fade above it: 0 none, 1 all.
double _painted(Element at) {
  var share = 1.0;
  for (var up = at.renderObject; up != null; up = up.parent) {
    if (up is RenderAnimatedOpacity) share *= up.opacity.value;
    if (up is RenderOpacity) share *= up.opacity;
  }
  return share;
}

/// Everything under the card that a held card must have to itself.
List<Element> _foot() => [
  ...find.byType(PrimaryButton).evaluate(),
  ...find.byType(NameTag).evaluate(),
];

Map<String, dynamic> _table(int players) {
  final me = sheet.recordedMe('me_look_stage');
  return switch (players) {
    3 => sheet.tableOf(me, leave: {sheet.dev.name, sheet.esme.name}),
    10 => sheet.tenLong(me),
    _ => me,
  };
}

void main() {
  for (final size in const [Size(360, 640), Size(412, 915)]) {
    for (final players in [3, 5, 10]) {
      testWidgets('04 held at ${size.width.round()}x${size.height.round()} '
          'with $players: no button and no tag painted, a second finger on '
          'the button sends nothing; let go, both are back', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final s = await ShellSetup.pump(tester, _table(players));
        await s.settle(tester);
        s.answerPost('/ready/', 'game/ready_look');
        expect(_foot(), hasLength(1 + players));
        final places = [for (final e in _foot()) tester.getRect(_of(e))];
        final button = tester.getCenter(find.byType(PrimaryButton));

        final held = await holdDown(tester, find.byType(FaceDownCard));
        for (final part in _foot()) {
          expect(_painted(part), 0, reason: '${part.widget}');
        }
        final second = await tester.startGesture(button);
        await tester.pump(fingerFrame);
        await second.up();
        await tester.pump();
        expect(s.posts('/ready/'), 0, reason: 'nothing under the card');

        await held.up();
        await tester.pump();
        await tester.pump(PaperFlip.turnBack);
        await tester.pump();
        for (final part in _foot()) {
          expect(_painted(part), 1, reason: '${part.widget}');
        }
        expect([for (final e in _foot()) tester.getRect(_of(e))], places);
        await pressAtLikeAFinger(tester, button);
        await s.settle(tester);
        expect(s.posts('/ready/'), 1, reason: 'the look unlocked Ready');
        await s.close(tester);
      });
    }
  }

  testWidgets('04: the button takes a press the frame the card is let go', (
    tester,
  ) async {
    final s = await ShellSetup.pump(tester, _table(5));
    await s.settle(tester);
    s.answerPost('/ready/', 'game/ready_look');
    final held = await holdDown(tester, find.byType(FaceDownCard));
    await held.up();
    await tester.pump();
    await pressLikeAFinger(tester, find.byType(PrimaryButton));
    await s.settle(tester);
    expect(s.posts('/ready/'), 1);
    await s.close(tester);
  });

  testWidgets('04: with the card shown by a screen reader, Ready can still be '
      'pressed', (tester) async {
    final semantics = tester.ensureSemantics();
    final s = await ShellSetup.pump(tester, _table(5));
    await s.settle(tester);
    s.answerPost('/ready/', 'game/ready_look');
    final hidden = SpokenCopy.hidden.fill({'target': CardCopy.headline});
    final card = find.semantics
        .byPredicate((node) => node.label.startsWith(hidden))
        .evaluate()
        .single;
    card.owner!.performAction(card.id, SemanticsAction.tap);
    await s.settle(tester);
    expect(find.byType(HeldFace), findsOneWidget);
    final ready = tester.getSemantics(find.byType(PrimaryButton));
    expect(
      ready.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
      reason: 'Ready takes a tap while the card is shown',
    );
    ready.owner!.performAction(ready.id, SemanticsAction.tap);
    await s.settle(tester);
    expect(s.posts('/ready/'), 1);
    await s.close(tester);
    semantics.dispose();
  });
}

Finder _of(Element e) => find.byElementPredicate((it) => it == e);
