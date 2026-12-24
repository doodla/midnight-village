part of 'face_content.dart';

/// The card of a player whose turn is over: who they are now, whose card it
/// was, every card they saw, how they win; nothing is left to do on it.
abstract final class FaceReport {
  /// What [result] made of the card of [played], the role this player had the
  /// turn of: dealt, or by a [copy]. Null where nothing has been told yet.
  static RoleSteps steps(
    RoleId played,
    NightResult result, {
    CopiedResult? copy,
    Set<RoleId>? inGame,
  }) {
    final text = copy == null
        ? RoleText.of(played, inGame: inGame)
        : RoleText.copied(played, inGame: inGame);
    final over = copy == null ? null : NightCopy.youAreNow;
    final copied = [
      if (copy != null) NightCopy.copied.fill({'name': copy.name}),
    ];
    final copiedCard = [
      if (copy != null)
        NightCopy.copiedCard.fill({
          'name': copy.name,
          'role': played.displayName,
        }),
    ];
    final copiedPieces = [
      if (copy != null) ...[
        const LookPiece(),
        CardPiece(played, label: copy.name),
      ],
    ];
    final own = copy == null ? played : RoleId.doppelganger;
    RoleSteps still(List<String> lines, List<StepPiece> act) =>
        RoleSteps(text.tonight(lines), act: act, over: over);
    RoleSteps now(
      RoleId role,
      Words morning,
      List<String> lines,
      List<StepPiece> act, {
      Words? over = NightCopy.youAreNow,
    }) => RoleSteps(
      RoleText.taken(role, inGame: inGame, morning: morning).tonight(lines),
      act: act,
      over: over,
    );
    return switch (result) {
      LoneWerewolfResult(:final look) => const FaceTeam.werewolves([]).steps(
        text,
        over: over,
        saw: look == null ? null : result.lines.skip(1).toList(),
        center: CenterPiece.seen([?look]),
      ),
      WerewolvesResult() ||
      MinionResult() ||
      MasonsResult() => result.told!.steps(text, over: over),
      SeerPlayerResult(:final name, :final role) => still(
        [...result.lines, ...copied],
        [const LookPiece(), CardPiece(role, label: name)],
      ),
      SeerCenterResult(:final cards) => still(
        [...result.lines, ...copied],
        [const LookPiece(), CenterPiece.seen(cards)],
      ),
      SwappedResult(:final a, :final b) => still(
        [...result.lines, ...copied],
        [
          CardPiece(null, label: a),
          const SwapPiece(),
          CardPiece(null, label: b),
        ],
      ),
      // The player it was taken from has this one's card since.
      RobbedResult(:final name, :final role) => now(
        role,
        RoleCopy.maySwap,
        [...copiedCard, ...result.lines],
        [...copiedPieces, const SwapPiece(), CardPiece(own, label: name)],
      ),
      DrunkResult(:final center) => still(
        [...copied, ...result.lines],
        [
          ...copiedPieces,
          const SwapPiece(),
          CardPiece(null, label: centerName(center)),
        ],
      ),
      NewCardResult(:final role) when role == own => still([
        ...copied,
        NightStoryCopy.still.fill({'role': played.displayName}),
      ], copiedPieces),
      NewCardResult(:final role) => now(role, RoleCopy.insomniacMorning, [
        ...copiedCard,
        NightStoryCopy.now.fill({'role': role.displayName}),
      ], copiedPieces),
      // A Robber who took no card is a Robber, on the Village's side.
      DidNothingResult() when played == RoleId.robber => now(
        played,
        RoleCopy.maySwap,
        [...copied, ...result.lines],
        const [],
        over: over,
      ),
      DidNothingResult() ||
      SleptResult() => still([...copied, ...result.lines], const []),
    };
  }
}
