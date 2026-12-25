import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/lobby_state.dart';
import '../domain/meant_for.dart';
import 'lobby_notifier.dart' show lobbyProvider;
import 'where_am_i_provider.dart';

/// What a tap at table [code] by [player] is for, as this phone knows it now:
/// the game its screen shows ([gameId]), else the one `/me/table/` last said.
/// Asked in the tap itself, once ([MeantFor]).
MeantFor meantNow(Ref ref, String code, {int? player, String? gameId}) {
  final stay = ref.read(lobbyProvider(code).exists)
      ? ref.read(lobbyProvider(code)).value?.joinedAt(player)
      : null;
  if (gameId != null) return MeantFor.after(gameId, joinedAt: stay);
  final table = ref.read(myTableProvider.exists)
      ? ref.read(myTableProvider).value
      : null;
  return table != null && table.lobbyCode == code && table.gameKnown
      ? MeantFor.after(table.gameId, joinedAt: stay)
      : MeantFor.unknownGame(joinedAt: stay);
}
