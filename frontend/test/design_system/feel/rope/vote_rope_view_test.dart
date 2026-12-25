import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/rope/rope_rehearsal.dart';
import 'package:midnight_village/design_system/feel/rope/rope_ribbon.dart';
import 'package:midnight_village/design_system/feel/rope/vote_rope.dart';
import 'package:midnight_village/design_system/feel/rope/vote_rope_view.dart';

const _frame = Duration(microseconds: 16667);

Future<RopeRibbon> _ribbon(WidgetTester tester) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 4), Paint());
  final strip = await tester.runAsync(
    () => recorder.endRecording().toImage(8, 4),
  );
  addTearDown(strip!.dispose);
  return RopeRibbon(strip, 8);
}

VoteRope _rope({bool still = false}) => VoteRope(
  nail: const Offset(200, 20),
  rest: const Offset(200, 60),
  still: still,
);

void main() {
  setUp(() => RopeRehearsal.done = false);

  testWidgets('it rehearses once a page, then asks for no frame', (
    tester,
  ) async {
    final ribbon = await _ribbon(tester);
    final rope = _rope();
    await tester.pumpWidget(VoteRopeView(rope: rope, ribbon: ribbon));
    for (var i = 0; i < 30; i++) {
      await tester.pump(_frame);
    }
    expect(RopeRehearsal.done, isTrue);
    expect(rope.size, 0, reason: 'the real rope still hangs on its nail');
    expect(SchedulerBinding.instance.transientCallbackCount, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(VoteRopeView(rope: _rope(), ribbon: ribbon));
    await tester.pump(_frame);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('a throw in the middle of the rehearsal flies at once', (
    tester,
  ) async {
    final ribbon = await _ribbon(tester);
    final rope = _rope();
    await tester.pumpWidget(VoteRopeView(rope: rope, ribbon: ribbon));
    await tester.pump(_frame);
    await tester.pump(_frame);
    rope.throwTo(const Rect.fromLTWH(20, 300, 80, 110));
    for (var i = 0; i < 60; i++) {
      await tester.pump(_frame);
    }
    expect(rope.shut, isTrue);
  });

  testWidgets('taken off the screen in the middle of it, nothing breaks', (
    tester,
  ) async {
    final ribbon = await _ribbon(tester);
    await tester.pumpWidget(VoteRopeView(rope: _rope(), ribbon: ribbon));
    await tester.pump(_frame);
    await tester.pump(_frame);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(_frame);
    expect(RopeRehearsal.done, isFalse);
  });

  testWidgets('reduce motion: there is no throw to rehearse', (tester) async {
    final ribbon = await _ribbon(tester);
    await tester.pumpWidget(
      VoteRopeView(rope: _rope(still: true), ribbon: ribbon),
    );
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });
}
