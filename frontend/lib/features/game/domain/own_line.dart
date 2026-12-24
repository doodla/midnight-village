import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/models/role.dart';
import 'end_board_metrics.dart';
import 'end_story.dart';
import 'my_card.dart';
import 'night_timeline.dart';

// The one line over the foot that says what the night did to this player's
// own card (docs/specs/frontend/end-board.md, section 3a): which of its three
// forms it takes, how its words are set to stay on one line, and its size.
// Pure arithmetic on measured words; `EndOwnLine` draws it.

/// Your card never moved; it moved once (who did it, and with whom it changed
/// places); or it is folded: the card you began with, the card you ended
/// with, and how many swaps lay between.
enum OwnLineKind { stayed, swap, folded }

/// The line's sizes, all but those of its words.
abstract final class OwnLineMetrics {
  static const across = 7.0;
  static const down = 2.0;
  static const face = Size(26, 34);
  static const portrait = 40.0;

  /// The pair of arrows between the two who changed places, and the arrow to
  /// the card it left you.
  static const arrows = Size(14, 28);
  static const next = Size(12, 20);

  /// Between two parts, and between a face and its name.
  static const air = 5.0;
  static const tie = 3.0;

  /// What a line's words may measure more when drawn than when planned.
  static const slack = 1.0;
}

/// A name on the line, whole: on one or two lines, in the names' own face or
/// (when [small]) in the tag face.
class OwnName {
  const OwnName(this.lines, this.width, {required this.small});

  final List<String> lines;
  final double width;
  final bool small;
}

/// A small card on the line, with its role's name on its strip.
typedef OwnCard = ({StoryFace face, Size size, double strip});

class OwnLine {
  const OwnLine._({
    required this.kind,
    required this.spoken,
    required this.width,
    required this.height,
    required this.share,
    this.role,
    this.doer,
    this.other,
    this.otherDid = false,
    this.dealt,
    this.held,
    this.faced = true,
    this.swapped = false,
    this.doerFaced = true,
    this.now = false,
    this.count,
  });

  final OwnLineKind kind;

  /// What a screen reader says: one plain sentence.
  final String spoken;
  final double width;
  final double height;

  /// The share of the phone's text size its words are set at: 1, or as much
  /// less as one line takes, never less than text size 1.
  final double share;

  /// Who did the one swap ([role] the face they did it with): a third player
  /// ([doer]), the one your card changed places with ([otherDid]), or you
  /// (neither). A third player's name has [EndCopy.swapped] under it, and
  /// their face beside it; the word, then the face, gives way to long names
  /// ([swapped], [doerFaced]).
  final RoleId? role;
  final OwnName? doer;
  final bool swapped;
  final bool doerFaced;
  final OwnName? other;
  final bool otherDid;

  /// The card you were dealt, and the one you ended with. A swap shows the
  /// face alone of the dealt one, and none where its names need the room
  /// ([faced]); a card that stayed is shown once, as [held].
  final OwnCard? dealt;
  final OwnCard? held;
  final bool faced;

  /// "2 swaps", on the folded line, and whether [EndCopy.now] stands before
  /// [held] (two swaps or more) or an arrow.
  final String? count;
  final bool now;
}

/// The line for [card] in [room] across. [nameLine] and [roleLine] are how
/// tall a line of a name and of a role's name are, [least] the least share of
/// the phone's text size words may be set at.
OwnLine ownLineOf(
  MyCard card, {
  required int viewerId,
  required String Function(int id) names,
  required double room,
  required double nameLine,
  required double roleLine,
  required double least,
  required EndMeasure measure,
}) {
  final words = _Words(measure, nameLine, roleLine);
  if (card.moves.isEmpty) {
    return _firstThatFits(least, room, (share) {
      final held = words.card(card.last, share);
      return OwnLine._(
        kind: OwnLineKind.stayed,
        spoken: EndCopy.spokenStayed.fill({
          'stayed': EndCopy.cardStayed,
          'held': card.last.strip.displayName,
        }),
        width:
            words.name(EndCopy.cardStayed) * share +
            OwnLineMetrics.air +
            held.size.width +
            2 * OwnLineMetrics.across +
            OwnLineMetrics.slack,
        height: held.size.height + 2 * OwnLineMetrics.down,
        share: share,
        held: held,
      );
    });
  }
  if (card.moves case [final move]) {
    final line = _swapLine(
      card,
      move,
      viewerId: viewerId,
      names: names,
      room: room,
      least: least,
      words: words,
    );
    if (line != null) return line;
  }
  final n = card.moves.length;
  final now = n > 1;
  final count = n == 1 ? EndCopy.oneSwap : EndCopy.swapCount.fill({'n': '$n'});
  return _firstThatFits(least, room, (share) {
    final dealt = words.card(card.dealt, share);
    final held = words.card(card.last, share);
    return OwnLine._(
      kind: OwnLineKind.folded,
      spoken: EndCopy.spokenSwaps.fill({
        'dealt': card.dealt.strip.displayName,
        'held': card.last.strip.displayName,
        'count': count,
      }),
      width:
          (words.name(NightCopy.you) + words.name(count)) * share +
          dealt.size.width +
          held.size.width +
          (now
              ? words.name(EndCopy.now) * share + OwnLineMetrics.slack
              : OwnLineMetrics.next.width) +
          4 * OwnLineMetrics.air +
          2 * (OwnLineMetrics.across + OwnLineMetrics.slack),
      height: dealt.size.height + 2 * OwnLineMetrics.down,
      share: share,
      dealt: dealt,
      held: held,
      count: count,
      now: now,
    );
  });
}

/// How finely a line's words come down to fit.
const _step = 0.02;

Iterable<double> _shares(double least) sync* {
  for (var s = 1.0; s > least; s -= _step) {
    yield s;
  }
  yield math.min(1, least);
}

/// [line] at the largest share of the phone's text size that fits [room]; at
/// the least one when none does.
OwnLine _firstThatFits(
  double least,
  double room,
  OwnLine Function(double share) line,
) {
  late OwnLine last;
  for (final share in _shares(least)) {
    last = line(share);
    if (last.width <= room) break;
  }
  return last;
}

/// One swap on one line: its names in their own face, then broken over two
/// lines, then in the tag face; then without your dealt face; and all of it
/// set smaller only after that. A third player's name has "swapped" under it
/// and their face beside it for as long as that fits: the word goes first (a
/// name on two lines leaves it no room), then the face in its place, then
/// both. Null when even that does not fit.
OwnLine? _swapLine(
  MyCard card,
  MyMove move, {
  required int viewerId,
  required String Function(int id) names,
  required double room,
  required double least,
  required _Words words,
}) {
  final you = PlayerPlace(viewerId);
  final place = move.first == you ? move.second : move.first;
  final other = switch (place) {
    PlayerPlace(:final playerId) => names(playerId),
    CenterPlace() => EndCopy.middleCard,
  };
  final otherDid = place == PlayerPlace(move.doer);
  final third = move.doer == viewerId || otherDid ? null : names(move.doer);
  final by = StoryCopy.who.fillIn([move.role.displayName, names(move.doer)]);
  final swap = switch (place) {
    _ when otherDid => EndCopy.swappedWithYou.fillIn([by]),
    _ when third != null => EndCopy.swappedYouAnd.fillIn([by, other]),
    PlayerPlace() => EndCopy.youSwapped.fillIn([other]),
    CenterPlace() => EndCopy.youSwappedMiddle,
  };
  const m = OwnLineMetrics.tie;
  final faceWide = OwnLineMetrics.face.width + m;
  for (final (swapped, doerFaced, faced, share) in [
    for (final (swapped, doerFaced) in [
      (third != null, true),
      if (third != null) ...const [
        (false, true),
        (true, false),
        (false, false),
      ],
    ])
      for (final share in _shares(least))
        for (final faced in const [true, false])
          (swapped, doerFaced, faced, share),
  ]) {
    final held = words.card(move.held, share);
    final tall = held.size.height;
    final rest =
        2 * OwnLineMetrics.across +
        (faced ? faceWide : 0) +
        words.name(NightCopy.you) * share +
        OwnLineMetrics.slack +
        OwnLineMetrics.air +
        OwnLineMetrics.arrows.width +
        OwnLineMetrics.air +
        (otherDid ? 2 * m + faceWide : 0) +
        OwnLineMetrics.air +
        OwnLineMetrics.next.width +
        held.size.width +
        (third == null
            ? 0
            : 2 * m + (doerFaced ? faceWide : 0) + OwnLineMetrics.air);
    final within = tall - (otherDid ? 2 * m : 0);
    for (final (otherSmall, otherBroken, doerBroken) in const [
      (false, false, false),
      (false, true, false),
      (false, false, true),
      (false, true, true),
      (true, false, false),
      (true, true, false),
      (true, false, true),
      (true, true, true),
    ]) {
      if (doerBroken && (third == null || swapped)) continue;
      final o = words.set(
        other,
        share,
        small: otherSmall,
        broken: otherBroken,
        within: within,
      );
      final d = third == null
          ? null
          : words.set(
              third,
              share,
              small: true,
              broken: doerBroken,
              within: tall - 2 * m,
            );
      if (o == null || (third != null && d == null)) continue;
      final under = swapped ? words.small(EndCopy.swapped, share) : 0.0;
      if (swapped && words.twoLines(share, small: true) > tall - 2 * m) {
        continue;
      }
      final width = rest + o.width + math.max(d?.width ?? 0, under);
      if (width > room) continue;
      return OwnLine._(
        kind: OwnLineKind.swap,
        spoken: EndCopy.spokenSwap.fill({
          'swap': swap,
          'held': move.held.strip.displayName,
        }),
        width: width,
        height: tall + 2 * OwnLineMetrics.down,
        share: share,
        role: move.role,
        doer: d,
        swapped: swapped,
        doerFaced: doerFaced,
        other: o,
        otherDid: otherDid,
        dealt: words.card(card.dealt, share),
        held: held,
        faced: faced,
      );
    }
  }
  return null;
}

/// The line's words, measured at the phone's text size.
class _Words {
  const _Words(this.measure, this.nameLine, this.roleLine);

  final EndMeasure measure;
  final double nameLine;
  final double roleLine;

  double name(String text) => measure(EndText.name, text);

  double small(String text, double share) =>
      measure(EndText.role, text) * share + OwnLineMetrics.slack;

  /// Two lines of words as drawn: each a whole number of points tall.
  double twoLines(double share, {required bool small}) =>
      2 * ((small ? roleLine : nameLine) * share).ceilToDouble();

  OwnCard card(StoryFace face, double share) {
    final strip = EndMetrics.stripFor(roleLine * share);
    const portrait = OwnLineMetrics.portrait;
    return (
      face: face,
      strip: strip,
      size: Size(
        math.max(
          portrait + 2 * EndMetrics.portraitInset,
          measure(EndText.role, face.strip.displayName) * share +
              EndMetrics.stripPad +
              2 * OwnLineMetrics.slack,
        ),
        EndMetrics.portraitInset +
            EndMetrics.portraitHeight(portrait) +
            EndMetrics.cardFoot +
            strip -
            EndMetrics.stripHeight,
      ),
    );
  }

  /// [text] on one line, or [broken] between two words where that leaves the
  /// narrower; null when it cannot be broken, or two lines pass [within].
  OwnName? set(
    String text,
    double share, {
    required bool small,
    required bool broken,
    required double within,
  }) {
    double wide(String t) =>
        measure(small ? EndText.role : EndText.name, t) * share +
        OwnLineMetrics.slack;
    if (!broken) return OwnName([text], wide(text), small: small);
    if (twoLines(share, small: small) > within) return null;
    OwnName? best;
    for (var at = text.indexOf(' '); at >= 0; at = text.indexOf(' ', at + 1)) {
      final lines = [text.substring(0, at), text.substring(at + 1)];
      final width = lines.map(wide).reduce(math.max);
      if (best == null || width < best.width) {
        best = OwnName(lines, width, small: small);
      }
    }
    return best;
  }
}
