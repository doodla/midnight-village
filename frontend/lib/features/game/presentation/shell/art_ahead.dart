import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/deck_pile.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/player_row.dart';
import '../../../../design_system/primitives/sealed_note.dart';
import '../../../../design_system/primitives/you_seal.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/end_art.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../domain/game_me.dart';
import '../../domain/screen_table.dart';

/// What the next screen of a game will draw, decoded while the screen before
/// it is up, one picture at a time (`precacheArt(paced: true)`, started by
/// `TableShell`), so the next screen's first frame is whole (#265). Declared
/// per screen: [of] is what to decode while [AppScreen] is up. A phone that
/// lands mid-game (a join, a restart) starts from the screen it lands on:
/// that screen's own pictures first (already being drawn, so they cost
/// nothing more), then the next one's.
///
/// - The night board (06): the dawn's talk (08) and the vote's sigils (09).
/// - The talk (08): the same, for a phone that arrives at the talk.
/// - The vote (09): the end board, which the vote warms itself
///   (`EndBoardArt.warm`: its art is cut and layered pictures, not only
///   `ArtImage`s).
/// - The deal (04) and every screen before the game: nothing; the start
///   decodes what a secret shows (`secretArt`).
abstract final class ArtAhead {
  static List<(ArtImage, Size)> of(
    AppScreen screen,
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) => switch (screen) {
    AppScreen.nightBoard ||
    AppScreen.talk => [...talk(me, skin, wolf), ...voteSigils(me, skin)],
    _ => const [],
  };

  /// The talk's square: each role of this game's deck in every window a
  /// pile may be given (`DeckPile.portraitWidths`: the square picks the size
  /// from the room left, and these round to one or two decodes), then each
  /// seated player's sigil on their tag, and your seal on your tag and on
  /// "My night".
  static List<(ArtImage, Size)> talk(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) {
    final art = skin.art;
    final seal = art.end.piece(EndPiece.seal);
    return [
      for (final role in me.deck.keys)
        for (final width in DeckPile.portraitWidths(skin.parts))
          (art.role(role, wolf: wolf), DeckPile.window(width)),
      for (final seat in me.seats)
        if (seat.token case final token?)
          if (seat.id != me.playerId)
            (art.token(token), const Size.square(NameTag.sigil))
          else
            for (final size in [NameTag.seal, SealedNote.seal])
              (art.token(token), Size.square(size * YouSeal.sigilShare)),
      for (final size in [NameTag.seal, SealedNote.seal])
        (seal, Size.square(size)),
    ];
  }

  /// The vote's slips: every other seated player's sigil at each size a
  /// slip may be given.
  static List<(ArtImage, Size)> voteSigils(GameMe me, Skin skin) => [
    for (final seat in me.seats)
      if (seat.token case final token? when seat.id != me.playerId)
        for (final size in const [
          PlayerRowSize.compact,
          PlayerRowSize.large,
          PlayerRowSize.grand,
        ])
          (skin.art.token(token), Size.square(size.token.size)),
  ];
}
