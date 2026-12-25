import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/art_precache.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/player_row.dart';
import '../../../../design_system/primitives/player_token.dart';
import '../../../../design_system/primitives/sealed_note.dart';
import '../../../../design_system/primitives/you_seal.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/end_art.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../domain/game_me.dart';
import '../../domain/screen_table.dart';
import 'table_changes.dart';

/// What the next screen of a game will draw, decoded while the screen before
/// it is up, one picture at a time (`precacheArt(paced: true)`, started by
/// `TableShell`), so the next screen's first frame is whole (#265). Declared
/// per change ([TableChanges], each change's `ready`): [of] is what to
/// decode while an [AppScreen] is up. A phone that lands mid-game (a join, a
/// restart) starts from the screen it lands on: that screen's own pictures
/// first (already being drawn, so they cost nothing more), then the next
/// one's.
///
/// - The night board (06): the dawn's stage (`SkyStage`), drawn first, then
///   the talk (08) and the vote's sigils (09).
/// - The talk (08): the same, for a phone that arrives at it (its header's
///   still sun is the stage's).
/// - The vote (09): its sigils; the end board the vote warms itself
///   (`EndBoardArt.warm`: its art is cut and layered pictures, not only
///   `ArtImage`s).
/// - The table (02, 03): the emblem of every friend who may still join
///   ([table]).
/// - The deal (04) and 01: nothing; the start decodes what a secret shows
///   (`secretArt`).
abstract final class ArtAhead {
  /// [practice]: at a table, whether practice players may sit there; null
  /// until the table is read, when nothing is decoded ahead of 02's own.
  static List<(ArtImage, Size)> of(
    AppScreen screen,
    GameMe? me,
    Skin skin,
    WerewolfPortrait wolf, {
    bool? practice,
  }) => switch (screen) {
    _ when atTable(screen) =>
      practice == null ? const [] : table(skin, practice: practice),
    _ when me == null => const [],
    _ => TableChanges.ready(screen, me, skin, wolf),
  };

  /// The table's emblems are read `together` (`precacheArt`): whoever joins
  /// next has any of them, and may join at any moment.
  static bool atTable(AppScreen screen) =>
      screen == AppScreen.table || screen == AppScreen.deck;

  /// Every emblem the server can hand out at a table, so whoever joins has
  /// theirs in their first frame: the people's, in an order only the server
  /// knows, and the practice players' once the host has switched them on
  /// ([practice]).
  static List<(ArtImage, Size)> table(Skin skin, {required bool practice}) => [
    for (final token in practice ? TokenId.values : TokenId.people)
      (skin.art.token(token), const Size.square(PlayerToken.tableArt)),
  ];

  /// The talk's square: this game's deck ([deckArt]), then each seated
  /// player's sigil on their name's tag, yours on your seal there and on "My
  /// night".
  static List<(ArtImage, Size)> talk(
    GameMe me,
    Skin skin,
    WerewolfPortrait wolf,
  ) {
    final art = skin.art;
    final seal = art.end.piece(EndPiece.seal);
    return [
      ...deckArt(skin, me.deck.keys, wolf),
      for (final seat in me.seats)
        if (seat.token case final token?) ...[
          if (seat.id != me.playerId)
            (art.token(token), const Size.square(NameTag.sigilArt))
          else
            for (final size in _seals)
              (art.token(token), Size.square(size * YouSeal.sigilShare)),
        ],
      for (final size in _seals) (seal, Size.square(size)),
    ];
  }

  /// Your seal on your tag and on "My night".
  static const _seals = [NameTag.sigilArt, SealedNote.seal];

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
