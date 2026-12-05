import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

/// The no-added-wait measure of a change of screen: the time from its cause
/// (the new stage given to the switcher) to the arriving screen's main
/// control being usable. Usable is all four at once, and staying so: it takes
/// a touch, it is at the place it rests (within half a pixel), at full ink
/// (within one step of 255), and no leaving screen is drawn over it.
abstract final class ActTime {
  static const from = 'from';
  static const to = 'to';

  static const control = Key('act-time-control');
  static const leaving = Key('act-time-leaving');

  /// Main's numbers, ms, per change name: what a change may not be later
  /// than.
  static Map<String, int> main() {
    final file = File('test/features/game/presentation/act_time_main.json');
    final raw = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    return {
      for (final MapEntry(:key, :value)
          in (raw['changes']! as Map<String, Object?>).entries)
        key: value! as int,
    };
  }

  /// A toy screen: [from] is one flat sheet, [to] another with a button at
  /// its foot, where a screen's main action sits. Each marks its parts as a
  /// real screen does ([ChangePart]: its board, its foot), so a change that
  /// moves parts on their own beats is measured as it plays.
  static Widget screen(String stage) => Material(
    child: stage == from
        ? const ChangePart(
            name: ScreenPart.board,
            child: ColoredBox(
              key: leaving,
              color: Color(0xFFFF0000),
              child: SizedBox.expand(),
            ),
          )
        : const ColoredBox(
            color: Color(0xFF0000FF),
            child: Column(
              children: [
                Expanded(
                  child: ChangePart(
                    name: ScreenPart.board,
                    child: SizedBox.expand(),
                  ),
                ),
                ChangePart(
                  name: ScreenPart.foot,
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: SizedBox(
                      width: 200,
                      height: 56,
                      child: TextButton(
                        onPressed: _none,
                        key: control,
                        child: Text('Go'),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
  );

  static void _none() {}

  static Widget app(Widget switcher, {bool still = false}) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: skinTheme(SkinId.fallback.skin),
    builder: (context, app) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: GroundScope(ground: GroundKind.night, child: app!),
    ),
    home: switcher,
  );

  /// Ms from the change to the control being usable for good, frame by
  /// frame (one ms each). [switcher] is the switcher showing a stage;
  /// [still], with reduce motion.
  static Future<int> measure(
    WidgetTester tester,
    Widget Function(String stage) switcher, {
    int most = 2000,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(switcher(from), still: still));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(switcher(to), still: still));
    final frames = <(Rect, bool, double, bool)>[];
    for (var ms = 0; ms <= most; ms++) {
      frames.add(_look(tester));
      if (!tester.binding.hasScheduledFrame && ms > 0) break;
      await tester.pump(const Duration(milliseconds: 1));
    }
    final rest = frames.last.$1;
    bool usable((Rect, bool, double, bool) f) =>
        f.$2 &&
        (f.$1.topLeft - rest.topLeft).distance <= 0.5 &&
        f.$1.size == rest.size &&
        f.$3 >= 254.5 / 255 &&
        !f.$4;
    var at = frames.length - 1;
    while (at > 0 && usable(frames[at - 1])) {
      at--;
    }
    expect(usable(frames.last), isTrue, reason: 'the control ends usable');
    return at;
  }

  static (Rect, bool, double, bool) _look(WidgetTester tester) {
    final finder = find.byKey(control);
    final box = tester.renderObject<RenderBox>(finder);
    final rect = box.localToGlobal(Offset.zero) & box.size;
    final hit = HitTestResult();
    tester.binding.hitTestInView(hit, rect.center, tester.view.viewId);
    final live = hit.path.any((entry) => entry.target == box);
    return (rect, live, _ink(box), _covered(tester, box, rect));
  }

  static double _ink(RenderBox box) {
    var ink = 1.0;
    for (RenderObject? at = box; at != null; at = at.parent) {
      ink *= switch (at) {
        RenderOpacity(:final opacity) => opacity,
        RenderAnimatedOpacity(:final opacity) => opacity.value,
        RenderPartedScreen() => at.inkOver(
          at.globalToLocal(box.localToGlobal(Offset.zero)) & box.size,
        ),
        _ => 1.0,
      };
    }
    return ink;
  }

  /// A leaving screen drawn after the control's, over where it is, with any
  /// ink.
  static bool _covered(WidgetTester tester, RenderBox control, Rect rect) {
    final leaving = find.byKey(ActTime.leaving, skipOffstage: false);
    if (leaving.evaluate().isEmpty) return false;
    final sheet = tester.renderObject<RenderBox>(leaving);
    final sheetRect = sheet.localToGlobal(Offset.zero) & sheet.size;
    if (!sheetRect.overlaps(rect) || _ink(sheet) == 0) return false;
    final up = <RenderObject>[];
    for (RenderObject? at = control; at != null; at = at.parent) {
      up.add(at);
    }
    RenderObject? sheetSide = sheet;
    while (sheetSide?.parent != null && !up.contains(sheetSide!.parent)) {
      sheetSide = sheetSide.parent;
    }
    final common = sheetSide?.parent;
    if (common
        is! ContainerRenderObjectMixin<
          RenderBox,
          ContainerParentDataMixin<RenderBox>
        >) {
      return false;
    }
    final controlSide = up[up.indexOf(common) - 1];
    for (
      var child = common.firstChild;
      child != null;
      child = common.childAfter(child)
    ) {
      if (child == controlSide) return true;
      if (child == sheetSide) return false;
    }
    return false;
  }
}
