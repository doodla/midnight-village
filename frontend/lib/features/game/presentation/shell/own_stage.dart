import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/game_me.dart';
import '../live_game.dart';

/// A game screen that hears the game itself, in its own stage only: what it
/// shows of the game ([shown]) builds it again, the rest does not, and the shell
/// round it is not built for either.
///
/// Once the game is past the screen's stage, or another player's, the screen
/// stays as it last was: it is leaving, and draws nothing of what comes next.
mixin OwnStage<W extends ConsumerStatefulWidget> on ConsumerState<W> {
  String get gameId;

  /// The game as the shell handed it to [widget]; null while it loads.
  LiveGame? handedBy(W widget);

  /// Whether [me] is of the stage this screen is for.
  bool inStage(GameMe me);

  late LiveGame? _game = handedBy(widget);

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    _game = handedBy(widget);
  }

  /// [read] of the game as this screen has it; the screen is built again when
  /// that changes (by `==`).
  T shown<T>(T Function(LiveGame? game) read) => ref.watch(
    liveGameProvider(gameId).select((now) => read(_own(now.value))),
  );

  LiveGame? _own(LiveGame? now) {
    if (now != null &&
        now.server.playerId == _game?.server.playerId &&
        inStage(now.server)) {
      _game = now;
    }
    return _game;
  }
}
