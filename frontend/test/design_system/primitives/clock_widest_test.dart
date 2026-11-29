import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';

/// The server's ceiling for every length a table sets.
const _shown = 'backend/apps/onuw/engine/validation.py';
const _server = '../$_shown';

void main() {
  test('the clock is as wide as the longest length a table may set', () {
    final source = File(_server).readAsStringSync();
    final match = RegExp(
      r'^MAX_TIMER_SECONDS = (\d+)$',
      multiLine: true,
    ).firstMatch(source);
    expect(match, isNotNull, reason: '$_shown: no MAX_TIMER_SECONDS');
    expect(
      ClockBanner.widest,
      int.parse(match!.group(1)!),
      reason:
          'frontend/lib/design_system/primitives/clock_banner.dart: '
          'ClockBanner.widest is not $_shown MAX_TIMER_SECONDS, so the '
          "number's slot is sized for the wrong longest reading. Fix: set "
          'ClockBanner.widest to MAX_TIMER_SECONDS',
    );
  });
}
