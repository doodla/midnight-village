part of 'face_content.dart';

/// The team a role is told when it wakes (#341): one named card each in the
/// picture on the held role's card ([steps]); when there is nobody, the words
/// say so.
@immutable
class FaceTeam {
  const FaceTeam._(this.role, this.label, this.names, {required this.withYou});

  /// The Werewolves, the viewer among them ([names]: the others; none for a
  /// lone Werewolf).
  const FaceTeam.werewolves(List<String> names)
    : this._(RoleId.werewolf, NightCopy.werewolves, names, withYou: true);

  /// The Werewolves as the Minion sees them, she not among them.
  const FaceTeam.minion(List<String> names)
    : this._(RoleId.werewolf, NightCopy.werewolves, names, withYou: false);

  /// The Masons, the viewer among them.
  const FaceTeam.masons(List<String> names)
    : this._(RoleId.mason, NightCopy.masons, names, withYou: true);

  /// The role on every member's card.
  final RoleId role;
  final Words label;

  /// The other members, as the server names them: one card each.
  final List<String> names;
  final bool withYou;

  /// What the card says first under "Tonight", or once the night is [past],
  /// when there are none.
  String? alone({bool past = false}) => names.isNotEmpty
      ? null
      : !withYou
      ? SawCopy.noWerewolves
      : role == RoleId.mason
      ? (past ? NightStoryCopy.wasOnlyMason : NightStoryCopy.onlyMason)
      : (past ? NightStoryCopy.wasOnlyWerewolf : NightStoryCopy.onlyWerewolf);

  /// The words there once the picture names the others.
  String _short({required bool past}) => switch (names.length) {
    _ when !withYou => past ? RoleCopy.minionWasUnseen : RoleCopy.minionUnseen,
    1 when role == RoleId.mason => RoleCopy.otherMason,
    1 => RoleCopy.otherWerewolf,
    _ when role == RoleId.mason => RoleCopy.otherMasons,
    _ => RoleCopy.otherWerewolves,
  };

  /// The card of [text]'s role with this team told on it. A lone Werewolf has
  /// the three cards she may look at pictured ([center]), and once she has
  /// looked or let it be, what she [saw] in place of the words that let her.
  RoleSteps steps(
    RoleText text, {
    String? over,
    CenterPiece? center,
    List<String>? saw,
  }) {
    final past = text.past;
    if (alone(past: past) case final nobody?) {
      return RoleSteps(
        past
            ? text.tonight([
                nobody,
                if (withYou && role == RoleId.mason) RoleCopy.otherMasonCenter,
                ...?saw,
              ])
            : saw == null
            ? text.answered(nobody)
            : text.tonight([nobody, ...saw]),
        over: over,
        act: [
          // Nothing looked at is nothing to picture once the turn is over.
          if (withYou &&
              role == RoleId.werewolf &&
              (saw == null || center != null)) ...[
            const LookPiece(),
            center ?? const CenterPiece(),
          ],
        ],
      );
    }
    return RoleSteps(
      text.tonight([_short(past: past)]),
      over: over,
      told: spoken,
      act: [
        const LookPiece(),
        for (final name in names) CardPiece(role, label: name),
      ],
    );
  }

  /// What a screen reader says of it: "Werewolves: You, Ida.", or that
  /// there is nobody ([alone]).
  String get spoken =>
      alone() ??
      SpokenCopy.team.fill({
        'team': label,
        'names': nameList([if (withYou) NightCopy.you, ...names]),
      });

  @override
  bool operator ==(Object other) =>
      other is FaceTeam &&
      other.role == role &&
      other.label == label &&
      other.withYou == withYou &&
      listEquals(other.names, names);

  @override
  int get hashCode => Object.hash(role, label, withYou, Object.hashAll(names));
}
