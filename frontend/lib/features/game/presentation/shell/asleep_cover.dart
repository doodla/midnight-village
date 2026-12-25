import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/sleep/table_sleep_provider.dart';

/// Over every screen of the shell while the table sleeps
/// ([tableAsleepProvider]): a tap anywhere wakes it and presses nothing
/// underneath, where what is shown may be hours old. Awake: nothing.
class AsleepCover extends ConsumerWidget {
  const AsleepCover({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(tableAsleepProvider)
      ? GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: ref.read(tableSleepProvider).wake,
          child: const SizedBox.expand(),
        )
      : const SizedBox.shrink();
}
