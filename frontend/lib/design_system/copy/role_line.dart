part of 'copy.dart';

/// A line of a role's card that names another role, so it reads true at every
/// table: what stands in a mark, `[tanner:, and no Tanner dies]`, is said only
/// when that role is in tonight's set, and what follows a bar in it,
/// `[tanner:, Werewolf or Tanner| or Werewolf]`, only when it is not
/// (operator, 24 December 2026).
@immutable
class RoleLine {
  const RoleLine(this.raw);

  final String raw;

  static final _mark = RegExp(r'\[(\w+):([^|\]]*)(?:\|([^\]]*))?\]');

  /// The roles a part of the line depends on.
  Iterable<RoleId> get roles =>
      _mark.allMatches(raw).map((m) => RoleId.values.byName(m[1]!));

  /// The line where [inGame] are the roles of the game, the whole deck, cards
  /// in the center too; null: no game to go by, so the whole line.
  Words among(Set<RoleId>? inGame) => Words._(
    raw.replaceAllMapped(_mark, (m) {
      final named = RoleId.values.byName(m[1]!);
      return (inGame == null || inGame.contains(named) ? m[2] : m[3]) ?? '';
    }),
  );

  @override
  String toString() => raw;
}
