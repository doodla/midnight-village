import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../phone_settings.dart';

/// The one place that decides whether the app moves less: what
/// `MediaQuery.disableAnimationsOf` says to everything under it is the
/// player's own choice here, and the phone's system setting until they have
/// made one. Round the whole app (`App`), so no movement asks anything else.
class LessMovement extends ConsumerWidget {
  const LessMovement({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(
      phoneSettingsProvider.select((s) => s.lessMovement),
    );
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(disableAnimations: chosen),
      child: child,
    );
  }
}
