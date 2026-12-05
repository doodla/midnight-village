part of 'held_face.dart';

/// A team in the portrait's place: its word, then one picture per member,
/// all the same size and as large as the room allows, a name under each
/// (wrapping between words, set smaller before it is ever cut).
class _TeamPicture extends StatelessWidget {
  const _TeamPicture(this.team);

  final FaceTeam team;

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    final members = team.members;
    final shape = context.roleArt(team.role).pixels.aspectRatio;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: Space.sm,
      children: [
        FitLine(team.label, style: type.headline.copyWith(color: ink)),
        Flexible(
          child: Row(
            spacing: Space.md,
            children: [
              for (final member in members)
                Expanded(
                  child: Center(
                    heightFactor: 1,
                    child: AspectRatio(
                      aspectRatio: shape,
                      child: _Portrait(member.portrait),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Row(
          spacing: Space.md,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final member in members)
              Expanded(
                child: FitWords(
                  member.caption,
                  style: type.display.copyWith(color: ink),
                  textAlign: TextAlign.center,
                  floor: ReadingFloor.act,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
