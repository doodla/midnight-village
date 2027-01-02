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

  /// The last game's list, from its end to the next deal: the friends who come
  /// home at play again ([Motion.playAgain]). Every phone has it; the lobby's
  /// own list some phones have by then and some have not.
  List<HouseLight>? _last;

  /// At 02 and 03 the list they show, followed without building the shell
  /// again as it changes, and [_last] over it after a game; from the talk on
  /// everyone, the light low where the phone is away ([StageProgress.gone]). Through the night the lobby's last word stays:
  /// the night says nothing of anyone. A game this phone comes to without the
  /// lobby starts with everybody home.
  List<HouseLight> now(WidgetRef ref, TableScreen? shown, LiveGame? game) {
    if (game != null) {
      final GameMe(:gameId, :seats, :progress) = game.me;
      final day = progress != null && progress.stage != ProgressStage.look;
      final known = _game == null || _game == gameId;
      _game = gameId;
      _last = null;
      if (!day && known && _homes.length == seats.length) return _homes;
      return _homes = [
        for (final seat in seats)
          day && progress.gone.contains(seat.id)
              ? HouseLight.dimmed
              : HouseLight.lit,
      ];
    }
    if (shown?.screen case AppScreen.table || AppScreen.deck) {
      if (_game != null) {
        // The next nightfall has none of the last game's friends.
        _last = _homes;
        _homes = const [];
        _game = null;
      }
      final code = ref.watch(myTableProvider.select((t) => t.value?.lobbyCode));
      if (code == null) return _last ?? _homes;
      final lobby = lobbyProvider(code);
      ref.listen(lobby, (_, now) => _homes = _seated(now.value) ?? _homes);
      _homes = _seated(ref.read(lobby).value) ?? _homes;
      return _last ?? _homes;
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
