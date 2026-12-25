import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/board/board_places.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/role.dart';
import 'end_bold_numbers.dart';
import 'end_bold_result.dart';
import 'end_bold_rope.dart';
import 'end_bold_votes.dart';
import 'end_bold_words.dart';

/// A card, face up, with its role's word on it.
class BoldCard {
  const BoldCard({
    required this.box,
    required this.tilt,
    required this.role,
    required this.word,
    required this.wordSize,
    this.copied = false,
  });

  final Rect box;
  final double tilt;

  /// The role it plays.
  final RoleId role;

  /// Its word's paper, on the board.
  final Rect word;
  final double wordSize;

  /// A Doppelganger's: her own role's word stands small over it.
  final bool copied;

  /// The Werewolves' side: its papers are red.
  bool get dark => role == RoleId.werewolf || role == RoleId.minion;
}

/// The end at rest: where everything on the board is, for one screen. Made once
/// for a result and a size; every mark that comes later has its place in it.
class BoldEndPlan {
  factory BoldEndPlan(
    BoardPlaces places,
    BoldResult result, {
    required BoldNames names,
    required BoldMeasure measure,
  }) {
    final few = (places.friends.length / 2).floor() < 3 && places.big;
    final size = few ? BoldEnd.roleFew : BoldEnd.role;
    Size paper(RoleId role, double size, {bool copied = false}) {
      final wide = math.max(
        measure(BoldFace.role, role.displayName, size),
        copied
            ? measure(
                BoldFace.role,
                RoleId.doppelganger.displayName,
                BoldEnd.role,
              )
            : 0.0,
      );
      return Size(
        wide + 2 * BoldEnd.roleSide,
        size * BoldEnd.roleLine +
            (copied ? BoldEnd.role * BoldEnd.roleLine : 0) +
            2 * BoldEnd.roleEnds,
      );
    }

    final papers = [
      for (final s in result.seats)
        paper(s.plays, size, copied: s.copied != null),
    ];
    final width = places.size.width;
    Rect wordOn(int i, double up) {
      final half = papers[i].width / 2 + BoldEnd.roleEdge;
      final x = places.friends[i].dx.clamp(half, math.max(half, width - half));
      return Rect.fromLTWH(
        x - papers[i].width / 2,
        places.cardAt(i).bottom - up - papers[i].height,
        papers[i].width,
        papers[i].height,
      );
    }

    final ropes = boldRopes(places, result.hanged);
    final middle = _middleWords(
      places,
      [for (final role in result.centre) paper(role, BoldEnd.role)],
      [
        for (var i = 0; i < papers.length; i++) wordOn(i, BoldMetrics.wordRest),
        for (final rope in ropes) rope.ring,
      ],
      few: few,
    );
    final at = placeBoldVotes(
      BoldBoard(
        width: width,
        card: places.card,
        nameSize: places.names.size,
        seats: places.friends,
        middleWords: middle,
        noOne: VoteCopy.noOne,
      ),
      [
        for (final (i, s) in result.seats.indexed)
          BoldSeat(
            name: i == result.viewer ? NightCopy.you : s.seat.name,
            roleWord: papers[i],
            vote: result.votes[i],
          ),
      ],
      hanged: result.hanged,
      shots: result.shots,
      names: names,
    );
    return BoldEndPlan._(
      places: places,
      result: result,
      names: at,
      cards: [
        for (final (i, s) in result.seats.indexed)
          BoldCard(
            box: places.cardAt(i),
            tilt: BoardPlaces.tilt(i),
            role: s.plays,
            copied: s.copied != null,
            word: wordOn(i, at[i].roleUp),
            wordSize: size,
          ),
      ],
      middle: [
        for (final (i, role) in result.centre.indexed)
          BoldCard(
            box: places.centerAt(i),
            tilt: BoardPlaces.centerTilt(i),
            role: role,
            word: middle[i],
            wordSize: BoldEnd.role,
          ),
      ],
      ropes: ropes,
    );
  }

  const BoldEndPlan._({
    required this.places,
    required this.result,
    required this.cards,
    required this.middle,
    required this.names,
    required this.ropes,
  });

  final BoardPlaces places;
  final BoldResult result;

  /// The friends', the viewer's last; and Left, Middle and Right.
  final List<BoldCard> cards;
  final List<BoldCard> middle;

  /// Each friend's name and vote arrow.
  final List<BoldPlace> names;
  final List<BoldRope> ropes;

  /// The side of [friend]'s card toward the screen's edge is its left one.
  bool leftward(int friend) =>
      places.friends[friend].dx <= places.size.width / 2;

  /// The winner's sprig, on the card's outer upper corner; it stands on the
  /// role's word where that had to go up.
  Rect sprig(int friend) {
    final card = cards[friend].box;
    final size = (card.width * BoldEnd.sprigShare).clamp(
      BoldEnd.sprigLeast,
      BoldEnd.sprigMost,
    );
    final out = size * BoldEnd.sprigOut;
    final wide = size * BoldEnd.sprigWide;
    final top = card.top - size * BoldEnd.sprigUp;
    return Rect.fromLTWH(
      leftward(friend) ? card.left - out : card.right + out - wide,
      math.min(top, cards[friend].word.top - size),
      wide,
      size,
    );
  }

  /// The hole of a shot.
  Rect hole(int friend) {
    final card = cards[friend].box;
    final size = math.min(BoldEnd.hole, card.width * BoldEnd.holeShare);
    return Rect.fromCenter(
      center: Offset(card.center.dx, card.top + card.height * BoldEnd.holeDown),
      width: size,
      height: size,
    );
  }

  /// A mark's stamp of [size]: centred under the friend's own name.
  Rect stamp(int friend, Size size) {
    final paper = names[friend].paper;
    final most = places.size.width - size.width - BoldEnd.stampEdge;
    return Offset(
          (paper.center.dx - size.width / 2).clamp(
            BoldEnd.stampEdge,
            math.max(BoldEnd.stampEdge, most),
          ),
          paper.bottom - BoldEnd.stampOver,
        ) &
        size;
  }
}

/// Where the center cards' words lie. Three side by side have room at the foot
/// of their cards only on a board with few friends: on any other, and where
/// they would touch, the middle one is at its card's top. The outer ones never
/// lie on the word of a friend beside them, nor under a rope.
List<Rect> _middleWords(
  BoardPlaces places,
  List<Size> papers,
  List<Rect> beside, {
  required bool few,
}) {
  final scale = places.centerScale;
  final wide = [for (final paper in papers) paper.width];
  bool meets(int i) =>
      (wide[i] + wide[i + 1]) / 2 + BoldEnd.roleApart >
      places.centers[i + 1].dx - places.centers[i].dx;
  final up = !few || meets(0) || meets(1);
  return [
    for (final (i, paper) in papers.indexed)
      () {
        final card = places.centerAt(i);
        final top = i == 1 && up
            ? card.top + BoldEnd.middleDown * scale
            : card.bottom - BoldEnd.middleUp * scale - paper.height;
        final x = card.center.dx - paper.width / 2;
        final box = Rect.fromLTWH(x, top, paper.width, paper.height);
        if (i == 1) return box;
        var (least, most) = (0.0, places.size.width - paper.width);
        for (final word in beside) {
          if (word.top > box.bottom || word.bottom < box.top) continue;
          if (word.center.dx < card.center.dx) {
            least = math.max(least, word.right + BoldEnd.roleApart);
          } else {
            most = math.min(most, word.left - BoldEnd.roleApart - paper.width);
          }
        }
        return Rect.fromLTWH(
          least > most ? x : x.clamp(least, most),
          top,
          paper.width,
          paper.height,
        );
      }(),
  ];
}
