import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../healing/healing.dart' show clockProvider;
import '../perf/field_beacon.dart';
import 'table_sleep.dart';
import 'unseen_stub.dart'
    if (dart.library.js_interop) 'unseen_web.dart'
    as platform;

/// For a page loaded out of sight (a browser loads a tab again by itself):
/// completes as someone first looks at it. Null: it was opened in sight.
/// Tests give theirs.
final unseenUntilProvider = Provider<Future<void>?>(
  (ref) => platform.unseenUntil(),
);

/// The app's one [TableSleep]. Coming back into sight wakes it: whoever reads
/// this provider before listening for the app's return finds it woken then.
final tableSleepProvider = Provider<TableSleep>((ref) {
  final unseen = ref.watch(unseenUntilProvider);
  final sleep = TableSleep(
    now: ref.watch(clockProvider),
    openedUnseen: unseen != null,
  );
  var over = false;
  unawaited(unseen?.then((_) => over ? null : sleep.wake()));
  final sight = AppLifecycleListener(onResume: sleep.wake);
  void hush() => FieldBeacon.quiet = sleep.quiet;
  sleep.addListener(hush);
  ref.onDispose(() {
    over = true;
    FieldBeacon.quiet = false;
    sight.dispose();
    sleep.dispose();
  });
  return sleep;
});

/// [TableSleep.asleep], for what is drawn from it.
class TableAsleep extends Notifier<bool> {
  @override
  bool build() {
    final sleep = ref.watch(tableSleepProvider);
    void changed() => state = sleep.asleep;
    sleep.addListener(changed);
    ref.onDispose(() => sleep.removeListener(changed));
    return sleep.asleep;
  }
}

final tableAsleepProvider = NotifierProvider<TableAsleep, bool>(
  TableAsleep.new,
);
