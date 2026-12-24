import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/back_policy.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import 'door_screen.dart';
import 'join_flow.dart';
import 'where_am_i_provider.dart';

/// 01's door again, for a friend whose seat the host freed ([JoinFlow
/// .seatGone]). Nothing is asked by itself and the screen may sleep: they may
/// have gone home. One tap sits them down again.
class FreedSeatScreen extends ConsumerWidget {
  const FreedSeatScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(joinFlowProvider);
    final auth = ref.watch(authProvider);
    void home() {
      if (GoRouterState.of(context).uri.path != '/') context.go('/');
    }

    void leave() {
      ref.read(joinFlowProvider.notifier).leaveDoor();
      home();
    }

    ref.listen(myTableProvider, (_, table) {
      if (table.value != null) home();
    });
    return BackHandler(
      onBack: leave,
      child: DoorView.freed(
        name: auth is AuthAuthenticated ? auth.user.displayName : '',
        sitting: flow.sitting,
        notSent: flow.retry,
        onSit: ref.read(joinFlowProvider.notifier).sitAgain,
        onLeave: leave,
      ),
    );
  }
}
