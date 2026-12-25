part of 'face_content.dart';

/// The card of a player whose turn is over: who they are now, whose card it
/// was, every card they saw, how they win; nothing is left to do on it.
abstract final class FaceReport {
  /// What [result] made of the card of [played], the role this player had the
  /// turn of: dealt, or by a [copy]. The line over the name says what
  /// happened, so it stays true if the card moves later; "You are now" is a
  /// Doppelganger's while her night goes on. [since]: the night is over, and
  /// whether the card may have moved after ([RoleText.after]); null at night.
  static RoleSteps steps(
    RoleId played,
    NightResult result, {
    CopiedResult? copy,
    Set<RoleId>? inGame,
    String? since,
  }) {
    final talk = since != null;
    RoleText now(RoleText text) => since == null ? text : text.after(since);
    final text = now(
      copy == null
          ? RoleText.of(played, inGame: inGame)
          : RoleText.copied(played, inGame: inGame),
    );
    final over = copy == null
        ? null
        : talk
        ? SawCopy.youCopied.fill({'name': copy.name})
        : NightCopy.youAreNow;
    final copied = [
      if (copy != null && !talk) NightCopy.copied.fill({'name': copy.name}),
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
    RoleSteps still(
      List<String> lines,
      List<StepPiece> act, {
      String? over,
      String? unseen,
    }) => RoleSteps(text.tonight(lines), act: act, over: over, unseen: unseen);
    // Another card is hers since: whose copy moved it is said in full; then
    // what the new card means, where its text tells of a turn. [past]: how the
    // slip says it once the night is over.
    RoleSteps moved(
      RoleId role,
      String over,
      List<StepPiece> act, {
      required String past,
      bool always = false,
    }) {
      final unplayed = RoleText.unplayed(role, by: played, past: talk);
      return RoleSteps(
        now(
          RoleText.taken(role, by: played, copy: copy != null, inGame: inGame),
        ).tonight([
          ...copiedCard,
          if (talk && (always || unplayed != null))
            past
          else if (unplayed != null)
            NightStoryCopy.became.fill({'role': RoleText.theOne(role)}),
          ?unplayed,
        ]),
        act: [...copiedPieces, ...act],
        over: over,
      );
    }

    return switch (result) {
      LoneWerewolfResult(:final look) => const FaceTeam.werewolves([]).steps(
        text,
        over: over,
        saw: result.lines.skip(1).toList(),
        center: look == null ? null : CenterPiece.seen([look]),
      ),
      WerewolvesResult() ||
      MinionResult() ||
      MasonsResult() => result.told!.steps(text, over: over),
      SeerPlayerResult(:final name, :final role) => still(
        [...result.lines, ...copied],
        [const LookPiece(), CardPiece(role, label: name)],
        over: over,
      ),
      SeerCenterResult(:final cards) => still(
        [...result.lines, ...copied],
        [const LookPiece(), CenterPiece.seen(cards)],
        over: over,
      ),
      SwappedResult(:final a, :final b) => still(
        [...result.lines, ...copied],
        [
          CardPiece(null, label: a),
          const SwapPiece(),
          CardPiece(null, label: b),
        ],
        over: over,
      ),
      // The player it was taken from has this one's card since: face up only
      // where nobody could have swapped it before. A copied Robber acts first;
      // one who was dealt it, after a Doppelganger.
      RobbedResult(:final name, :final role) => moved(
        role,
        SawCopy.youTook.fill({'name': name}),
        [
          const SwapPiece(),
          CardPiece(
            copy != null || inGame?.contains(RoleId.doppelganger) == false
                ? own
                : null,
            label: name,
          ),
        ],
        past: NightStoryCopy.robbed.fill({
          'name': name,
          'role': RoleText.theOne(role),
        }),
      ),
      // The card he gave the center is one he never looked at again.
      DrunkResult(:final center) => still(
        copiedCard,
        [
          ...copiedPieces,
          const SwapPiece(),
          CardPiece(null, label: centerName(center)),
        ],
        unseen: NightStoryCopy.drunk.fill({
          'pos': centerName(center).toLowerCase(),
        }),
      ),
      // Her own card, still hers: the line says whom she copied too.
      NewCardResult(:final role) when role == own && talk => still(
        [
          copy == null
              ? NightStoryCopy.stayed.fill({'role': played.displayName})
              : NightStoryCopy.copiedStill.fill({
                  'copied': copy.name,
                  'role': RoleText.one(played),
                }),
        ],
        copiedPieces,
        over: copy == null ? SawCopy.cardNow : null,
      ),
      NewCardResult(:final role) when role == own => still(
        [
          ...copied,
          NightStoryCopy.still.fill({'role': played.displayName}),
        ],
        copiedPieces,
        over: over ?? SawCopy.cardNow,
      ),
      NewCardResult(:final role) => moved(
        role,
        SawCopy.cardNow,
        const [],
        past: NightStoryCopy.changed.fill({'role': RoleText.theOne(role)}),
        always: true,
      ),
      // A Robber who took no card is a Robber, on the Village's side.
      DidNothingResult() when played == RoleId.robber => RoleSteps(
        now(
          RoleText.taken(
            played,
            by: played,
            copy: copy != null,
            took: false,
            inGame: inGame,
          ),
        ).tonight([...copied, ...result.lines]),
        act: const [],
        over: over,
      ),
      DidNothingResult() || SleptResult() => still(
        [...copied, ...result.lines],
        const [],
        over: over,
      ),
    };
  }
}
