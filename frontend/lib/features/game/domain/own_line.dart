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
  static const down = 2.0;
  static const face = Size(26, 34);

  /// The paper round a face.
  static const edge = 1.5;
  static const portrait = 40.0;

  /// The pair of arrows between the two who changed places.
  static const arrows = Size(14, 28);

  /// Between two parts; between a face and its name; and where the line goes
  /// on to someone or something else.
  static const air = 5.0;
  static const tie = 3.0;
  static const apart = 12.0;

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
    this.dealt,
    this.held,
    this.faced = true,
    this.swapped = false,
    this.doerFaced = true,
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

  /// Who did the one swap, when it was not you, with [role]'s face and
  /// [EndCopy.swapped] under the name; the face, then the word, gives way to
  /// long names ([doerFaced], [swapped]).
  final RoleId? role;
  final OwnName? doer;
  final bool swapped;
  final bool doerFaced;

  /// Who or what your card changed places with; null when that is the [doer].
  final OwnName? other;

  /// The card you were dealt, and the one you ended with. A swap shows the
  /// face alone of the dealt one, and none where its names need the room
  /// ([faced]); a card that stayed is shown once, as [held].
  final OwnCard? dealt;
  final OwnCard? held;
  final bool faced;

  /// "2 swaps", on the folded line.
  final String? count;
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
            words.wide(EndCopy.cardStayed, share) +
            OwnLineMetrics.air +
            held.size.width,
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
          words.wide(NightCopy.you, share) +
          OwnLineMetrics.air +
          dealt.size.width +
          OwnLineMetrics.apart +
          words.wide(EndCopy.now, share) +
          OwnLineMetrics.air +
          held.size.width +
          OwnLineMetrics.apart +
          words.wide(count, share),
      height: dealt.size.height + 2 * OwnLineMetrics.down,
      share: share,
      dealt: dealt,
      held: held,
      count: count,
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

/// One swap on one line: who did it, the other place, and you last, so that
/// "now" is said of nobody else. Too wide, its names are broken over two lines,
/// then set in the tag face; then the doer's face goes, then your own dealt
/// one; then all of it is set smaller; and "swapped" goes last (a name on two
/// lines leaves it no room). Null when even that does not fit.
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
  final doer = move.doer == viewerId ? null : names(move.doer);
  final other = switch (place) {
    PlayerPlace(:final playerId) when playerId == move.doer => null,
    PlayerPlace(:final playerId) => names(playerId),
    CenterPlace() => EndCopy.middleCard,
  };
  final by = StoryCopy.who.fillIn([move.role.displayName, names(move.doer)]);
  final swap = switch ((doer, other)) {
    (_, null) => EndCopy.swappedWithYou.fillIn([by]),
    (_?, final other?) => EndCopy.swappedYouAnd.fillIn([by, other]),
    (null, final other?) =>
      place is CenterPlace
          ? EndCopy.youSwappedMiddle
          : EndCopy.youSwapped.fillIn([other]),
  };
  final faceWide = OwnLineMetrics.face.width + OwnLineMetrics.tie;
  for (final (swapped, share, (doerFaced, faced)) in [
    for (final swapped in [if (doer != null) true, false])
      for (final share in _shares(least))
        for (final faces in [
          if (doer != null) (true, true),
          (false, true),
          (false, false),
        ])
          (swapped, share, faces),
  ]) {
    final held = words.card(move.held, share);
    final tall = held.size.height;
    final rest =
        (doerFaced ? faceWide : 0) +
        (doer == null || other == null ? 0 : OwnLineMetrics.apart) +
        OwnLineMetrics.air +
        OwnLineMetrics.arrows.width +
        OwnLineMetrics.air +
        (faced ? faceWide : 0) +
        words.wide(EndCopy.youNow, share) +
        OwnLineMetrics.air +
        held.size.width;
    final under = swapped ? EndCopy.swapped : null;
    for (final otherSet in words.sets(other, share, within: tall)) {
      for (final doerSet in words.sets(
        doer,
        share,
        within: tall,
        under: under,
      )) {
        final width = rest + (otherSet?.width ?? 0) + (doerSet?.width ?? 0);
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
          doer: doerSet,
          swapped: swapped,
          doerFaced: doerFaced,
          other: otherSet,
          dealt: words.card(card.dealt, share),
          held: held,
          faced: faced,
        );
      }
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

  double wide(String text, double share, {bool small = false}) =>
      measure(small ? EndText.role : EndText.name, text) * share +
      OwnLineMetrics.slack;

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

  /// The ways to set [name], the widest first: whole on one line, or broken
  /// between two words; in its own face, then in the tag face. Only those no
  /// taller than [within], with the word [under] it. One null for no name.
  Iterable<OwnName?> sets(
    String? name,
    double share, {
    required double within,
    String? under,
  }) sync* {
    if (name == null) {
      yield null;
      return;
    }
    for (final small in const [false, true]) {
      double across(String t) => wide(t, share, small: small);
      final twoFit = twoLines(share, small: small) <= within;
      if (under == null) {
        yield OwnName([name], across(name), small: small);
        if (twoFit) {
          if (_broken(name, across) case (final lines, final width)?) {
            yield OwnName(lines, width, small: small);
          }
        }
      } else if (twoFit) {
        yield OwnName(
          [name],
          math.max(across(name), across(under)),
          small: small,
        );
      }
    }
  }

  /// [text] broken where that leaves the narrower; null for one word.
  static (List<String>, double)? _broken(
    String text,
    double Function(String) across,
  ) {
    (List<String>, double)? best;
    for (var at = text.indexOf(' '); at >= 0; at = text.indexOf(' ', at + 1)) {
      final lines = [text.substring(0, at), text.substring(at + 1)];
      final width = lines.map(across).reduce(math.max);
      if (best == null || width < best.$2) best = (lines, width);
    }
    return best;
  }
}
