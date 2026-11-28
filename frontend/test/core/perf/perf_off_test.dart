import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/design_system/perf/field_start.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('off (the default)', () {
    test('the recorder is the constant null object: no state, and every '
        'hook returns nothing, so a tap, a request or a socket message '
        'makes no object, starts no timer and adds no listener', () {
      expect(Perf.recorder, same(const PerfOff()));
      const off = PerfOff();
      expect(off.on, isFalse);
      expect(off.httpQueued(), isNull);
      expect(off.playerRequestStarted(), isNull);
    });

    test('starting the app with no switch leaves it off: no pointer route '
        'and nothing else changed', () {
      final routes =
          GestureBinding.instance.pointerRouter.debugGlobalRouteCount;
      startPerfField();
      expect(Perf.recorder, same(const PerfOff()));
      expect(
        GestureBinding.instance.pointerRouter.debugGlobalRouteCount,
        routes,
      );
    });
  });

  test('on, the recorder listens to the pointer, and stops when taken off', () {
    final router = GestureBinding.instance.pointerRouter;
    final before = router.debugGlobalRouteCount;
    final recorder = FieldRecorder(now: () => 0, controlAt: (_, _) => null)
      ..install();
    expect(router.debugGlobalRouteCount, before + 1);
    recorder.uninstall();
    expect(router.debugGlobalRouteCount, before);
  });
}
