import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/village/friend_house.dart' show HouseLight;
import '../../../lobby/domain/lobby_state.dart';
import '../../../lobby/presentation/lobby_notifier.dart';
import '../../../lobby/presentation/where_am_i_provider.dart';
import '../../domain/game_me.dart' show GameMe;
import '../../domain/screen_table.dart';
import '../../domain/stage_progress.dart';
import '../live_game.dart';
import '../table_screen.dart';

/// Who is home at the table, for the houses on the hill (`VillageScope`), as
/// the shell last knew it.
class TableHomes {
  var _homes = const <HouseLight>[];

  /// The game [_homes] is of; null while it is the lobby's, for the next one.
  String? _game;

  /// At 02 and 03 the list they show, followed without building the shell
  /// again as it changes; from the talk on everyone but who has left
  /// ([StageProgress.gone]). Through the night the lobby's last word stays:
  /// the night says nothing of anyone. A game this phone comes to without the
  /// lobby starts with everybody home.
  List<HouseLight> now(WidgetRef ref, TableScreen? shown, LiveGame? game) {
    if (game != null) {
      final GameMe(:gameId, :seats, :progress) = game.me;
      final day = progress != null && progress.stage != ProgressStage.look;
      final known = _game == null || _game == gameId;
      _game = gameId;
      if (!day && known && _homes.length == seats.length) return _homes;
      return _homes = [
        for (final seat in seats)
          day && progress.gone.contains(seat.id)
              ? HouseLight.out
              : HouseLight.lit,
      ];
    }
    if (shown?.screen case AppScreen.table || AppScreen.deck) {
      final code = ref.watch(myTableProvider.select((t) => t.value?.lobbyCode));
      if (code == null) return _homes;
      final lobby = lobbyProvider(code);
      ref.listen(lobby, (_, now) => _homes = _seated(now.value) ?? _homes);
      final read = _seated(ref.read(lobby).value);
      if (read == null && _game != null) {
        // Not read yet: the last game's friends are the ones who come home
        // ([Motion.playAgain]); the next nightfall has none of them.
        final went = _homes;
        _homes = const [];
        _game = null;
        return went;
      }
      _homes = read ?? _homes;
      _game = null;
    }
    return _homes;
  }

  List<HouseLight>? _seated(LobbyState? lobby) => lobby == null
      ? null
      : [
          for (var seat = 0; seat < lobby.seatedCount; seat++)
            lobby.players.elementAtOrNull(seat)?.connected ?? true
                ? HouseLight.lit
                : HouseLight.dimmed,
        ];
}
