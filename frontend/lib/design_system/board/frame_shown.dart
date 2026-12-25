import 'package:flutter/scheduler.dart';

/// Waits until a frame drawn from now on is on the page: only then does the
/// phone have the pictures that are new in it. Two are asked for before it
/// listens, since the first may be dropped for the second, and then more until
/// one is told of, for the browser tells only with a later frame. Where nobody
/// tells, [_enough] frames are taken as shown. Each is asked for: on a still
/// screen none comes by itself.
Future<void> frameShown() async {
  final binding = SchedulerBinding.instance;
  Future<void> frame() {
    binding.ensureVisualUpdate();
    return binding.endOfFrame;
  }

  await frame();
  await frame();
  var shown = false;
  void told(List<FrameTiming> _) => shown = true;

  binding.addTimingsCallback(told);
  for (var asked = 0; !shown && asked < _enough; asked++) {
    await frame();
  }
  binding.removeTimingsCallback(told);
}

const _enough = 24;

/// Calls [dispose] on pictures that have just left the board, once a frame
/// without them is on the page. Earlier, the worker that draws in a browser may
/// be the last to hold one, and it cannot free it: the picture would stay in
/// memory for good.
Future<void> letGoWhenGone(VoidCallback dispose) async {
  await frameShown();
  dispose();
}
