import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/healing/healing.dart' show clockProvider;
import '../../core/storage/device_preferences.dart';
import '../../features/game/domain/game_me.dart';
import '../../design_system/skin/skin_choice.dart'
    show devicePreferencesProvider;
import '../game/domain/game_outcome.dart';
import 'kept_game.dart';

final eveningsProvider = Provider<Evenings>(
  (ref) => Evenings(
    ref.watch(devicePreferencesProvider),
    now: ref.watch(clockProvider),
  ),
);

/// The finished games this phone remembers, on this phone only: nothing is
/// sent, and a phone that keeps nothing (a private tab, a full or cleared
/// storage) plays on as if this were not here.
///
/// Each game has a key of its own, so two tabs never write over each other,
/// and every read is fresh. Forgetting leaves the forgotten games' ids: an
/// end board still open, here or in another tab, cannot write them back.
class Evenings {
  Evenings(this._device, {required DateTime Function() now}) : _now = now;

  final DevicePreferences _device;
  final DateTime Function() _now;

  static const _kept = 'mv.kept.v1.';
  static const _forgotten = 'mv.forgotten.v1.';
  static const mostGames = 100;
  static const _year = Duration(days: 365);

  /// Keeps [gameId]'s result as the end board shows it to player [me].
  Future<void> keep(
    String gameId,
    GameOutcome outcome, {
    required GamePhase phase,
    required int me,
  }) async {
    final game = KeptGame.of(outcome, phase: phase, me: me, now: _now());
    if (game == null) return;
    final kept = await _device.readStrings(_kept);
    if (kept.containsKey('$_kept$gameId')) return;
    if (await _device.readString('$_forgotten$gameId') != null) return;
    await _device.writeString('$_kept$gameId', game.toJson());
    await _prune({...kept, '$_kept$gameId': game.toJson()});
  }

  /// The games kept, the newest day first.
  Future<List<KeptGame>> games() async => [
    for (final text in (await _device.readStrings(_kept)).values)
      ?KeptGame.fromJson(text),
  ]..sort((a, b) => b.day.compareTo(a.day));

  /// The last evening played: who else was there, those of its last game
  /// first. Null when nothing is kept.
  Future<({DateTime day, List<String> friends})?> last() async {
    final all = await games();
    if (all.isEmpty) return null;
    final day = all.first.day;
    return (
      day: day,
      friends: {
        for (final game in all.where((g) => g.day == day))
          for (final friend in game.friends)
            if (friend.id != game.me) friend.name,
      }.toList(),
    );
  }

  /// Forgets everything. The answer brings it back for as long as it is
  /// held ("Undo"): nothing else does.
  Future<Forgotten> forget() async {
    final kept = await _device.readStrings(_kept);
    for (final key in kept.keys) {
      await _device.writeString(
        key.replaceFirst(_kept, _forgotten),
        _now().toIso8601String(),
      );
    }
    await _device.remove(kept.keys);
    return Forgotten._(kept);
  }

  Future<void> undo(Forgotten forgotten) async {
    for (final MapEntry(:key, :value) in forgotten._games.entries) {
      await _device.writeString(key, value);
    }
    await _device.remove([
      for (final key in forgotten._games.keys)
        key.replaceFirst(_kept, _forgotten),
    ]);
  }

  /// The last [mostGames], none older than a year; nor the ids of games
  /// forgotten that long ago, or in a form this build does not read.
  Future<void> _prune(Map<String, String> kept) async {
    final oldest = _now().subtract(_year);
    final days = {
      for (final MapEntry(:key, :value) in kept.entries)
        key: KeptGame.fromJson(value)?.day,
    };
    final newest = days.keys.toList()
      ..sort((a, b) => (days[b] ?? oldest).compareTo(days[a] ?? oldest));
    final forgotten = await _device.readStrings(_forgotten);
    await _device.remove([
      for (final (i, key) in newest.indexed)
        if (i >= mostGames || !(days[key]?.isAfter(oldest) ?? false)) key,
      for (final MapEntry(:key, :value) in forgotten.entries)
        if (!(DateTime.tryParse(value)?.isAfter(oldest) ?? false)) key,
    ]);
  }
}

/// What a forget took away, until it is let go.
@immutable
class Forgotten {
  const Forgotten._(this._games);

  final Map<String, String> _games;

  bool get isEmpty => _games.isEmpty;
}
