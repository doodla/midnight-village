import 'dart:math' as math;
import 'dart:ui' show clampDouble;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/story_card.dart';
import '../primitives/twine.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import 'night_story.dart';
import 'story_slip.dart';

part 'story_pieces.dart';

/// The measures of a story's picture.
abstract final class StoryMetrics {
  /// The widest a portrait gets, and the narrowest before the cards become
  /// chips (a face with its words beside it).
  static const widest = 176.0;
  static const narrowest = 52.0;
  static const step = 2.0;

  /// Between rows: at least this (a thread and its head), and at most this
  /// more from the height to spare.
  static const rowGap = 32.0;
  static const rowGapMore = 24.0;

  /// Between the cards of a row: beside each other; a swap between them (two
  /// arcs); a look across.
  static const manyGap = Space.sm;
  static const swapGap = 72.0;
  static const lookGap = 40.0;

  /// The room's edge, and the slip, are at least this far from a card.
  static const over = Space.sm;
  static const overSlip = Space.md;

  /// A chip's art, the taller first, and the gap between chips.
  static const chipFaces = [48.0, 40.0, 32.0];
  static const chipGap = Space.sm;

  /// A chip of one line: its art, and the gap between such chips.
  static const lineFace = 24.0;
  static const lineGap = Space.xs;
  static const lineGapTight = Space.xxs;

  /// [over] and [overSlip] where the gaps give way.
  static const overTight = Space.xxs;
  static const overSlipTight = Space.sm;

  /// The least of a slip that slides: its heading and a line or two.
  static const slipLeastHeight = 72.0;

  /// The swap's arcs bow this far; the two threads of a swap between rows
  /// stand this far either side of the cards' middle.
  static const bow = 26.0;
  static const apart = 12.0;

  /// A thread starts and ends this far off a card's edge.
  static const off = 3.0;

  /// The steps the words go down by, from the phone's text size to 1.
  static const scaleStep = 0.1;

  /// The slip's words where size 1 does not fit either: its body at the
  /// reading floor.
  static const slipLeast = ReadingFloor.act / 16;
}

/// What gives way where a story does not fit, a step at a time.
enum StorySqueeze {
  /// Nothing: cards, or chips with the role under the name.
  none,

  /// The chips are one line each: the face and its paper say the role.
  line,

  /// The slip's first sentence is its short form.
  brief,

  /// The gaps are at their least.
  tight;

  double get over => this == tight ? StoryMetrics.overTight : StoryMetrics.over;
  double get overSlip =>
      this == tight ? StoryMetrics.overSlipTight : StoryMetrics.overSlip;
}

/// Where everything of a story lies in a room: the slip at its foot, as wide
/// as the room; over it every card's box (by its place) with the threads
/// between them, or, with little room, a chip for each card the night was
/// about ([chips]); and the text size it is all set at ([scaler]).
class StoryPlan {
  StoryPlan._({
    required this.cards,
    required this.headers,
    required this.window,
    required this.strip,
    required this.threads,
    required this.chips,
    required this.slip,
    required this.scaler,
    required this.slipScaler,
    required this.size,
    required this.fits,
    required this.squeeze,
    required this.said,
    required this.unplayed,
    required this.since,
  });

  final List<(StoryRef, Rect)> cards;

  /// Each card's tab height, by its place.
  final Map<StoryRef, double> headers;
  final double window;
  final double strip;
  final List<(TwineRoute, TwineKind, bool)> threads;

  /// The cards are [StoryChip]s, with no threads.
  final bool chips;
  final Rect slip;
  final TextScaler scaler;

  /// The slip's words may be set smaller than the cards'.
  final TextScaler slipScaler;
  final Size size;

  /// Nothing slides: every word of the slip is in view.
  final bool fits;
  final StorySqueeze squeeze;

  /// The chips are one line each.
  bool get line => chips && squeeze != StorySqueeze.none;

  /// The slip's sentence: [NightStory.line] beside your own card, else
  /// [NightStory.inChips] or [NightStory.brief].
  final StoryLine said;

  /// The slip says [NightStory.unplayed].
  final bool unplayed;

  /// The slip says whether the card may have moved.
  final bool since;

  /// The gaps are at their least.
  bool get tight => squeeze == StorySqueeze.tight;

  /// How many times a story has been laid out (the words measured and the
  /// size found): a test counts it to see that a clock's tick does none.
  @visibleForTesting
  static int layouts = 0;

  /// The plan of [story] in [room]: at the phone's text size as cards or
  /// chips, giving way by the steps of [StorySqueeze]; where even the last
  /// does not fit, the same with the words set smaller until it does, to size
  /// 1 and the slip's to the reading floor; then without
  /// [NightStory.unplayed]; then without the line that the
  /// card cannot have moved (that it may have is never left out); and only
  /// then do the slip's last lines slide, that line with them.
  static StoryPlan of(BuildContext context, NightStory story, Size room) {
    layouts++;
    final phone = MediaQuery.textScalerOf(context);
    final most = phone.scale(16) / 16;
    const one = TextScaler.noScaling;
    final sizes = [
      (phone, phone),
      for (
        var s = most - StoryMetrics.scaleStep;
        s > 1;
        s -= StoryMetrics.scaleStep
      )
        (TextScaler.linear(s), TextScaler.linear(s)),
      if (most > 1) (one, one),
      if (most >= 1) (one, const TextScaler.linear(StoryMetrics.slipLeast)),
    ];
    final moved = story.wins.mayHaveMoved;
    for (final (unplayed, since) in [
      if (story.unplayed != null) (true, true),
      (false, true),
      if (!moved) (false, false),
    ]) {
      for (final (scaler, words) in sizes) {
        final pieces = _Pieces(context, story, scaler);
        for (final squeeze in StorySqueeze.values) {
          if (squeeze == StorySqueeze.brief && story.brief == story.inChips) {
            continue;
          }
          final tight = squeeze == StorySqueeze.tight;
          StoryPlan? placed(StoryLine said, _Picture? Function(double) draw) {
            final slip = StorySlip.heightOf(
              context,
              story,
              room.width,
              words,
              said: said,
              unplayed: unplayed,
              since: since,
              tight: tight,
            );
            final over = room.height - slip - squeeze.over - squeeze.overSlip;
            final picture = draw(over);
            if (picture == null || picture.height > over) return null;
            return _placed(
              picture,
              room,
              slip,
              scaler,
              words,
              squeeze: squeeze,
              said: said,
              unplayed: unplayed,
              since: since,
              fits: true,
            );
          }

          final plan = switch (squeeze) {
            StorySqueeze.none =>
              placed(
                    story.line,
                    (over) => pieces.largest(Size(room.width, over)),
                  ) ??
                  placed(
                    story.inChips,
                    (over) => StoryMetrics.chipFaces
                        .map((face) => pieces.chips(room.width, face))
                        .where((p) => p.height <= over)
                        .firstOrNull,
                  ),
            StorySqueeze.line => placed(
              story.inChips,
              (_) => pieces.lines(room.width),
            ),
            StorySqueeze.brief || StorySqueeze.tight => placed(
              story.brief,
              (_) => pieces.lines(room.width, tight: tight),
            ),
          };
          if (plan != null) return plan;
        }
      }
    }
    final (scaler, words) = sizes.last;
    const squeeze = StorySqueeze.tight;
    final picture = _Pieces(
      context,
      story,
      scaler,
    ).lines(room.width, tight: true, fit: true)!;
    return _placed(
      picture,
      room,
      math.max(
        StoryMetrics.slipLeastHeight,
        room.height - picture.height - squeeze.over - squeeze.overSlip,
      ),
      scaler,
      words,
      squeeze: squeeze,
      said: story.brief,
      unplayed: false,
      since: true,
      fits: false,
    );
  }

  /// [picture] in the middle of what is over the slip, the slip at the foot.
  static StoryPlan _placed(
    _Picture picture,
    Size room,
    double slip,
    TextScaler scaler,
    TextScaler slipScaler, {
    required StorySqueeze squeeze,
    required StoryLine said,
    required bool unplayed,
    required bool since,
    required bool fits,
  }) {
    final height = math.max(
      room.height,
      squeeze.over + picture.height + squeeze.overSlip + slip,
    );
    final spare =
        height - slip - squeeze.over - squeeze.overSlip - picture.height;
    final down = Offset(0, squeeze.over + spare / 2);
    TwineRoute moved(TwineRoute r) =>
        TwineRoute(r.from + down, r.control + down, r.to + down);
    return StoryPlan._(
      cards: [for (final (ref, r) in picture.cards) (ref, r.shift(down))],
      headers: picture.headers,
      window: picture.window,
      strip: picture.strip,
      threads: [
        for (final (route, kind, head) in picture.threads)
          (moved(route), kind, head),
      ],
      chips: picture.chips,
      slip: Rect.fromLTWH(0, height - slip, room.width, slip),
      scaler: scaler,
      slipScaler: slipScaler,
      size: Size(room.width, height),
      fits: fits,
      squeeze: squeeze,
      said: said,
      unplayed: unplayed,
      since: since,
    );
  }
}
