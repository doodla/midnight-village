import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/requests/player_request.dart';
import '../../../core/storage/refused_storage.dart';
import '../../../core/storage/tab_storage.dart';
import '../../../core/web/reader_start.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../lobby/presentation/join_flow.dart'
    show joinDraftProvider, joinFlowProvider;
import '../../lobby/presentation/scan/scan_session.dart';
import '../../lobby/presentation/where_am_i_provider.dart';
import '../domain/game_me.dart' show GamePhase;
import 'new_build_provider.dart';

/// Whether the app runs in a browser. A test says so itself.
final inBrowserProvider = Provider<bool>((_) => kIsWeb);

/// The tab's storage opened anew, as the next start of the page finds it.
final tabOpenerProvider = Provider<TabStorage Function()>(
  (_) => openTabStorage,
);

/// [ReaderStart] with what the app knows: never during a game, a request on
/// its way or a scan. Null where no reader's typing is lost (the installed
/// app) and where a new start would lose the sign-in ([storageRefused]).
/// Started by `App`.
final readerStartProvider = Provider<ReaderStart?>((ref) {
  if (!ref.watch(inBrowserProvider) || storageRefused) return null;
  final start = ReaderStart(
    openTab: ref.read(tabOpenerProvider),
    reload: () => ref.read(pageReloadProvider)(),
    busy: () =>
        storageRefused || // Told at the first write, too.
        _inGame(ref) ||
        tapsOnTheWay(ref) ||
        ref.read(joinFlowProvider).busy != null ||
        ref.read(scanSessionProvider).open,
    kept: (field) => _kept(ref, field),
  );
  void requestsChanged() {
    if (playerRequestsOut.value == 0) start.settled();
  }

  playerRequestsOut.addListener(requestsChanged);
  ref.onDispose(() {
    playerRequestsOut.removeListener(requestsChanged);
    start.dispose();
  });
  // The seat is read after the join's own answer.
  ref.listen(joinFlowProvider.select((flow) => flow.busy), (_, busy) {
    if (busy == null) start.settled();
  });
  start.begin();
  return start;
});

bool _inGame(Ref ref) {
  if (!ref.read(myTableProvider.exists)) return false;
  final table = ref.read(myTableProvider).value;
  return table?.gameId != null && table?.gamePhase != GamePhase.results;
}

/// The field holds nothing, or what is there again after a new start: 01's
/// draft, or this account's own name.
bool _kept(Ref ref, BuildContext field) {
  final text = field
      .findAncestorStateOfType<EditableTextState>()
      ?.textEditingValue
      .text;
  if (text == null || text.isEmpty) return true;
  final draft = ref.read(joinDraftProvider);
  return text == draft.name ||
      text.toUpperCase() == draft.code.toUpperCase() ||
      text == _ownName(ref);
}

String? _ownName(Ref ref) {
  if (!ref.read(authProvider.exists)) return null;
  final auth = ref.read(authProvider);
  return auth is AuthAuthenticated ? auth.user.displayName : null;
}
