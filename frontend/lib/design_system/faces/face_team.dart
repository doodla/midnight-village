part of 'face_content.dart';

/// One of a team on a held face: a picture over a caption (a name, "You").
@immutable
class FaceMember {
  const FaceMember(this.caption, this.portrait);

  final String caption;
  final FacePortrait portrait;

  @override
  bool operator ==(Object other) =>
      other is FaceMember &&
      other.caption == caption &&
      other.portrait == portrait;

  @override
  int get hashCode => Object.hash(caption, portrait);
}

/// The team a role is told when it wakes (#341), as the held face draws it:
/// the team's word over one picture per member, the role's own art on each.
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

  /// Whose art each member wears.
  final RoleId role;
  final Words label;

  /// The other members, as the server names them.
  final List<String> names;
  final bool withYou;

  /// Each one drawn, in order: "You" first; "Only you" for a role alone;
  /// "No one" (the moon: nobody seen) for a Minion with no Werewolves.
  List<FaceMember> get members {
    final art = RoleFacePortrait(role);
    return [
      if (withYou)
        FaceMember(names.isEmpty ? NightCopy.onlyYou : NightCopy.you, art),
      for (final name in names) FaceMember(name, art),
      if (!withYou && names.isEmpty)
        const FaceMember(NightCopy.noOne, MoonFacePortrait()),
    ];
  }

  /// What a screen reader says of it.
  String get spoken => SpokenCopy.team.fill({
    'team': label,
    'names': nameList([for (final member in members) member.caption]),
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
