import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import '../../core/perf/on_glass.dart';
import '../../core/web/start_done_stub.dart'
    if (dart.library.js_interop) '../../core/web/start_done_web.dart';
import '../../design_system/skin/skin_id.dart';
import '../../design_system/skin_loader.dart';
import 'recording.dart';
import 'speed_pages.dart';
import 'speed_run.dart';
import 'speed_scope.dart';

/// Whether this page was opened to measure the phone (`/speed`, by its
/// address alone: nothing in the app leads to it).
bool opensSpeedRun(Uri page) =>
    kIsWeb && page.path.replaceFirst(RegExp(r'/$'), '') == '/speed';

/// `main` at `/speed`: the live start without what a measured phone must not
/// have: no beacon, analytics, sound or service worker of a first visit, and
/// memory in place of the phone's storage. `?auto=1` presses Start.
Future<void> speedMain(Uri page) async {
  // The router starts at the table, and the address stays as it is.
  setUrlStrategy(null);
  final recording = Recording.parse(
    await rootBundle.loadString(Recording.asset, cache: false),
  );
  await storeInMemory(recording);
  final run = SpeedRun(
    recording: recording,
    picturesReady: SkinLoader().prepare(
      SkinId.fallback.skin,
      opening: WidgetsBinding.instance.waitUntilFirstFrameRasterized,
    ),
  );
  runApp(SpeedApp(run: run));
  await waitForWebRaster(WidgetsBinding.instance.waitUntilFirstFrameRasterized);
  webFirstPicture();
  if (page.queryParameters['auto'] == '1') unawaited(run.start());
}
