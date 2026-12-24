import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/feel/control_taps.dart';
import 'package:midnight_village/design_system/feel/press.dart';

import '../../helpers/finger.dart';

void main() {
  late List<String?> heard;
  late VoidCallback stop;

  setUp(() {
    heard = [];
    stop = ControlTaps.instance.listen(heard.add);
  });
  tearDown(() => stop());

  Future<void> pump(WidgetTester tester, {bool enabled = true}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: Semantics(
              label: 'Share',
              button: true,
              container: true,
              onTap: enabled ? () {} : null,
              child: Pressable(
                enabled: enabled,
                builder: (_, _, child) => child!,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => heard.add('done'),
                  child: const SizedBox(width: 80, height: 80),
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('a finger\'s tap is heard with the control\'s words, before the '
      'control acts', (tester) async {
    await pump(tester);
    await pressLikeAFinger(tester, find.byType(Pressable));
    expect(heard, ['Share', 'done']);
    stop();
    await pressLikeAFinger(tester, find.byType(Pressable));
    expect(heard, ['Share', 'done', 'done'], reason: 'nobody listens');
  });

  testWidgets('a control that is off, and a finger that slid away, are no '
      'tap', (tester) async {
    await pump(tester, enabled: false);
    await pressLikeAFinger(tester, find.byType(Pressable));
    expect(heard, ['done'], reason: 'the tap itself, not heard');
    heard.clear();
    await pump(tester);
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(Pressable)),
    );
    await finger.moveBy(const Offset(0, 300));
    await finger.up();
    expect(heard, isEmpty);
  });

  testWidgets('a screen reader\'s tap is heard too, once', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    final node = tester.getSemantics(find.bySemanticsLabel('Share'));
    tester.platformDispatcher.onSemanticsActionEvent!(
      SemanticsActionEvent(
        type: SemanticsAction.tap,
        nodeId: node.id,
        viewId: tester.view.viewId,
      ),
    );
    expect(heard, ['Share']);
    semantics.dispose();
  });

  test('one listener stopping does not stop another', () {
    final other = <String?>[];
    final stopOther = ControlTaps.instance.listen(other.add);
    stop();
    ControlTaps.instance.other();
    expect(heard, isEmpty);
    expect(other, [null]);
    stopOther();
  });
}
