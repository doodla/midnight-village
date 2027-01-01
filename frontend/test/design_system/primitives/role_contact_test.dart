import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/feel/control_taps.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';

const _remove = 'Take one out';

void main() {
  late ValueNotifier<bool> lit;
  final actions = <String>[];
  final card = find.byType(RoleCard);
  final minus = find.byIcon(Icons.remove);

  Future<void> show(
    WidgetTester tester, {
    bool selected = false,
    double height = 150,
  }) async {
    actions.clear();
    lit = ValueNotifier(selected);
    addTearDown(lit.dispose);
    await pumpSkinned(
      tester,
      SizedBox(
        width: 100,
        height: height,
        child: ValueListenableBuilder<bool>(
          valueListenable: lit,
          builder: (context, selected, _) => RoleCard(
            role: RoleId.minion,
            lit: selected,
            count: selected ? 1 : 0,
            removeLabel: _remove,
            onTap: () {
              actions.add('add');
              lit.value = true;
            },
            onRemove: () {
              actions.add('remove');
              lit.value = false;
            },
          ),
        ),
      ),
    );
  }

  for (final quick in [false, true]) {
    testWidgets('add and remove keep their original presses '
        '(${quick ? "lift before first paint" : "frames while down"})', (
      tester,
    ) async {
      await show(tester);
      Future<void> press(Finder target) async {
        if (!quick) {
          await pressLikeAFinger(tester, target);
          return;
        }
        // As in press_parts_harness, this case measures precisely the
        // frame immediately after a down and up. The other case includes
        // real frames under the finger, including the release animation.
        await plainTap(
          tester,
          target,
          why: 'the first picture after a quick lift must keep the contact',
        );
        await tester.pump();
      }

      final part = tester.element(
        find.ancestor(
          of: find.text('Minion'),
          matching: find.byType(Pressable),
        ),
      );
      await press(card);
      expect(part.mounted, isTrue, reason: 'removing the press clears the ink');
      expect(minus, findsOneWidget);
      final corner = tester.element(
        find.ancestor(of: minus, matching: find.byType(Pressable)),
      );
      await press(minus);
      expect(corner.mounted, isTrue, reason: 'the minus just took the tap');
      expect(part.mounted, isTrue);
      expect(minus, findsNothing);
      expect(actions, ['add', 'remove']);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(corner.mounted, isFalse);
      expect(part.mounted, isFalse);
    });
  }

  testWidgets('the full corner adds when unlit and removes only when lit', (
    tester,
  ) async {
    await show(tester);
    final words = <String?>[];
    addTearDown(ControlTaps.instance.listen(words.add));
    final top = tester.getTopLeft(card);
    const edge = RoleCard.removeTarget;
    final inside = top + const Offset(edge - 1, edge - 1);
    final outside = top + const Offset(edge + 1, edge - 1);
    expect(find.bySemanticsLabel(RegExp(_remove)), findsNothing);
    await pressAtLikeAFinger(tester, inside);
    expect(find.bySemanticsLabel(RegExp(_remove)), findsOneWidget);
    await pressAtLikeAFinger(tester, outside);
    await pressAtLikeAFinger(tester, inside);
    expect(find.bySemanticsLabel(RegExp(_remove)), findsNothing);
    await pressAtLikeAFinger(tester, inside);
    expect(actions, ['add', 'add', 'remove', 'add']);
    expect(words, ['Minion', 'Minion', _remove, 'Minion']);
  });

  testWidgets('the bottom of a tall card keeps taking taps when it lights', (
    tester,
  ) async {
    await show(tester, height: 220);
    final bottom = tester.getBottomLeft(card) + const Offset(20, -3);
    await pressAtLikeAFinger(tester, bottom);
    expect(minus, findsOneWidget);
    await pressAtLikeAFinger(tester, bottom);
    expect(actions, ['add', 'add']);
  });

  for (final returns in [false, true]) {
    testWidgets(
      'a lost remove target ignores a late lift (target returns: $returns)',
      (tester) async {
        await show(tester, selected: true);
        final words = <String?>[];
        addTearDown(ControlTaps.instance.listen(words.add));
        // A change from elsewhere removes this exact target under a
        // finger. Even the same role lighting up again must not rearm it.
        final finger = await tester.startGesture(tester.getCenter(minus));
        await tester.pump(fingerFrame);
        lit.value = false;
        await tester.pump(fingerFrame);
        expect(minus, findsNothing);
        if (returns) {
          lit.value = true;
          await tester.pump(fingerFrame);
          expect(minus, findsOneWidget);
        }
        await finger.up();
        await tester.pump();
        expect(actions, isEmpty);
        expect(words, isEmpty);
        await pressLikeAFinger(tester, returns ? minus : card);
        expect(actions, [returns ? 'remove' : 'add']);
        expect(words, [returns ? _remove : 'Minion']);
      },
    );
  }

  testWidgets('a canceled press leaves the corner ready for another finger', (
    tester,
  ) async {
    await show(tester, selected: true);
    final words = <String?>[];
    addTearDown(ControlTaps.instance.listen(words.add));
    await pressAtLikeAFinger(tester, tester.getCenter(minus), lift: false);
    expect(actions, isEmpty);
    expect(words, isEmpty);
    await pressLikeAFinger(tester, minus);
    expect(actions, ['remove']);
    expect(words, [_remove]);
  });
}
