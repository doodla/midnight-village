import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The games this phone was there to see dealt, in this run: the host's deal
/// answered, or `game_started` heard on a connection already in use. Such a
/// deal is at the night's start, so the night falls at once. Any other game
/// (the word of it missed: named by `/me/table/`, or by the `game_started` a
/// connection opens with) may be at any stage: its own `/me/` says which.
class DealHeard {
  final _games = <String>{};

  void add(String gameId) => _games.add(gameId);

  bool of(String gameId) => _games.contains(gameId);
}

/// The one [DealHeard] of this run.
final dealHeardProvider = Provider<DealHeard>((ref) => DealHeard());
