import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/game_me.dart';
import '../../domain/stage_progress.dart';
import '../live_game.dart';
import 'night_screen.dart';

/// What the shell builds from of a game: which screen, the houses on the hill,
/// the lost sign, the night board's turn, and the end board's whole game. A
/// screen hears what it shows itself (`OwnStage`), so a friend's ready or a tap
/// that changes none of this does not build the shell.
@immutable
class ShellGame {
  const ShellGame._(this._parts);

  /// [board]: the night board's own turn while it may stay past it
  /// (`NightBoard.onKeep`), which is drawn with the night's latest results.
  factory ShellGame.of(AsyncValue<LiveGame> now, {GameMe? board}) {
    final game = now.value;
    final me = game?.me;
    final progress = me?.progress;
    final day = progress != null && progress.stage != ProgressStage.look;
    final open = me != null && NightScreen.boardOpen(me);
    return ShellGame._([
      now.hasError,
      game?.fetchFailing,
      me?.playerId,
      me?.phase,
      me?.window,
      open,
      if (open) me else if (me != null) board?.withNightOf(me) else null,
      // The houses: who has left, from the talk on (`TableHomes`).
      me?.seats.length,
      day,
      day ? progress.gone.join(',') : null,
      me?.phase == GamePhase.results ? game : null,
    ]);
  }

  final List<Object?> _parts;

  @override
  bool operator ==(Object other) =>
      other is ShellGame && listEquals(other._parts, _parts);

  @override
  int get hashCode => Object.hashAll(_parts);
}
