import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'browser_vibrates_stub.dart'
    if (dart.library.js_interop) 'browser_vibrates_web.dart';

part 'vibration.g.dart';

/// Whether this phone can vibrate at all, so "Vibration" is a setting here: the
/// Android and iOS apps, and a page in an Android browser that has the call
/// ([browserVibrates]). An iPhone's browsers have none; a computer's may have
/// it with nothing to move. The one place that decides it.
@visibleForTesting
bool canVibrate({
  required bool web,
  required TargetPlatform platform,
  required bool browserVibrates,
}) => switch (platform) {
  TargetPlatform.android => !web || browserVibrates,
  TargetPlatform.iOS => !web,
  _ => false,
};

@Riverpod(keepAlive: true)
bool phoneVibrates(Ref ref) => canVibrate(
  web: kIsWeb,
  platform: defaultTargetPlatform,
  browserVibrates: browserVibrates(),
);
