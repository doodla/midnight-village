part of 'face_content.dart';

/// The team a role is told when it wakes (#341), as the held face draws it:
/// the team's word over one end-board card each, the viewer's own first where
/// she is one of them; a word more when there is nobody else.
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

  /// The line over the cards on "You": the team's word, or "No Werewolves"
  /// for a Minion with none.
  Words get heading =>
      withYou || names.isNotEmpty ? label : NightCopy.noWerewolves;

  /// The night board's title while she sees them: the line over the cards, or
  /// "Only you" for a lone Mason.
  Words get boardTitle =>
      withYou && names.isEmpty ? NightCopy.onlyYou : heading;

  /// What a screen reader says of the member [name]'s card on the board.
  String spokenOn(String name) =>
      (withYou ? SpokenCopy.teammate : SpokenCopy.member).fill({
        'name': name,
        'role': role.displayName,
      });

  /// What stands in the cards' place when there are none: "Only you" for a
  /// role alone, "No one" under a copied Minion's text.
  String? get alone => names.isNotEmpty
      ? null
      : withYou
      ? NightCopy.onlyYou
      : NightCopy.noOne;

  /// The page that tells it on "You", [dealt] the viewer's role: her own name
  /// for it only where the team's word does not say it.
  FacePage pageFor(RoleId dealt) => FacePage(
    portrait: RoleFacePortrait(dealt),
    told: this,
    tag: withYou ? null : NightCopy.you,
    name: withYou ? null : dealt.displayName,
    lines: const [],
  );

  /// What a screen reader says of it on "You": as drawn there.
  String get spokenOnYou => heading == label ? spoken : heading;

  /// What a screen reader says of it: "Werewolves: You, Ida."
  String get spoken => SpokenCopy.team.fill({
    'team': label,
    'names': nameList([
      if (alone case final word?)
        word
      else ...[
        if (withYou) NightCopy.you,
        ...names,
      ],
    ]),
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
