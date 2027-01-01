import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/card_flight.dart';
import '../primitives/face_down_card.dart';
import '../skin/art_set.dart' show TokenId;
import '../skin/dress.dart';

/// The player's own card on the night board, "You": face down, the same card
/// back 04 shows, in the place and at the size of a table card. Nothing on it
/// or in what it says to a screen reader names the role (owner, 28 November
/// 2026: "the own role card should be hidden as well"); the role is seen only
/// while the card is held (the board's `TeachingHold`, 04's hold), and the
/// ring is on it only on a device that has never held a face, as on 04.
class OwnNightCard extends StatelessWidget {
  const OwnNightCard({
    super.key = boardKey,
    required this.owner,
    required this.cardWidth,
    required this.nameSize,
    required this.nameHeight,
    required this.tapExtra,
    required this.selected,
    required this.teaching,
    this.asks = false,
    this.lifts = 0,
    required this.onTap,
  });

  /// Where the board's own card is, for a test or a move to find it.
  static const boardKey = ValueKey<Type>(OwnNightCard);

  final TokenId? owner;
  final double cardWidth;
  final double nameSize;
  final double nameHeight;
  final double tapExtra;
  final bool selected;
  final bool teaching;
  final bool asks;
  final int lifts;
  final VoidCallback onTap;

  /// It is where 04's card lands as the night opens (`CardFlight`): carried
  /// face down, as its own back.
  @override
  Widget build(BuildContext context) => CardFlightTo(
    tag: CardFlightTag.own,
    flying: context.dress.isPaper
        ? (context) => LayoutBuilder(
            builder: (context, box) => FaceDownCard.paperBack(
              context,
              width: box.maxWidth,
              owner: owner,
              selected: selected,
              hold: teaching,
              // 04's sharp picture, scaled down as it lands.
              decodeAt: FaceDownSize.hero.mock,
            ),
          )
        : null,
    child: FaceDownCard(
      size: FaceDownSize.board,
      cardWidth: cardWidth,
      nameSize: nameSize,
      nameHeight: nameHeight,
      tapExtra: tapExtra,
      owner: owner,
      ownerName: NightCopy.you,
      youName: true,
      selected: selected,
      hold: teaching,
      asks: asks,
      lifts: lifts,
      semanticLabel: NightCopy.you,
      onTap: onTap,
    ),
  );
}
