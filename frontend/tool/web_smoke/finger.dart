import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:midnight_village/core/perf/perf_env.dart';
import 'package:midnight_village/features/speed/hand.dart';
import 'package:web/web.dart' as web;

// A list for finger.test.cjs to drag: `turns` has one row for each turn of the
// screen: the pictures the app has built by then, the moves it has had and the
// time (ms).
// `pageFinger(x, y, far, ms)` drags it with the speed run's own finger.
void main() {
  var built = 0, moves = 0;
  final turns = <JSAny?>[].toJS;
  globalContext['turns'] = turns;
  void turn(double _) {
    turns.callMethod(
      'push'.toJS,
      [built.toJS, moves.toJS, perfNow().toJS].toJS,
    );
    web.window.requestAnimationFrame(turn.toJS);
  }

  WidgetsFlutterBinding.ensureInitialized();
  GestureBinding.instance.pointerRouter.addGlobalRoute((event) {
    if (event is PointerMoveEvent) moves++;
  });
  SchedulerBinding.instance.addPersistentFrameCallback((_) => built++);
  globalContext['pageFinger'] =
      ((double x, double y, double far, int ms) =>
              Hand(now: perfNow, onMoved: (_) {})
                  .stroke(
                    (part) => Offset(x, y - far * part),
                    Duration(milliseconds: ms),
                  )
                  .toJS)
          .toJS;
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ListView.builder(
        itemExtent: 60,
        itemBuilder: (_, i) => ColoredBox(
          color: i.isEven ? const Color(0xFF223344) : const Color(0xFF445566),
        ),
      ),
    ),
  );
  web.window.requestAnimationFrame(turn.toJS);
}
