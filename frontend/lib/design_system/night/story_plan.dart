import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/story_card.dart';
import '../primitives/twine.dart';
import '../skin/skin.dart';
import 'night_story.dart';

/// The measures of a story's picture.
abstract final class StoryMetrics {
  static const portraitShape = StoryCardFace.portraitShape;

  /// The widest a portrait gets, and the narrowest before the picture
  /// scrolls.
  static const widest = 150.0;
  static const narrowest = 28.0;
  static const step = 2.0;

  /// Between the cards of a row: two, three or more; a thread across.
  static const pairGap = 30.0;
  static const manyGap = 14.0;
  static const acrossGap = 52.0;

  /// A portrait narrower than this, and the sheet is set tight instead: less
  /// air on it, so the faces and the words get the room.
  static const roomy = 72.0;

  /// Who may have moved your card: their portraits' share of your own's, the
  /// largest and least they get, and the gap between them.
  static const moverShare = 0.5;
  static const moverWidest = 64.0;
  static const moverLeast = 26.0;
  static const moverGap = Space.sm;

  /// The two threads of a swap stand this far either side of the cards'
  /// middle.
  static const apart = 12.0;

  /// A thread starts and ends this far off a card's edge.
  static const off = 3.0;
}

/// The air of a story's sheet: round it, its edge to what is on it, between
/// rows a thread crosses, between rows none does, over the sentence, over who
/// may have moved your card (it parts them from your night), and over their
/// words.
enum _Air {
  roomy(
    round: Space.sm,
    side: Space.md,
    end: Space.lg,
    thread: 36,
    rows: Space.xl,
    slip: Space.md,
    movers: Space.lg,
    moved: Space.sm,
  ),
  tight(
    round: Space.xxs,
    side: Space.sm,
    end: Space.sm,
    thread: 28,
    rows: Space.md,
    slip: Space.sm,
    movers: Space.sm,
    moved: Space.xs,
  );

  const _Air({
    required this.round,
    required this.side,
    required this.end,
    required this.thread,
    required this.rows,
    required this.slip,
    required this.movers,
    required this.moved,
  });

  final double round;
  final double side;
  final double end;
  final double thread;
  final double rows;
  final double slip;
  final double movers;
  final double moved;
}

/// Where everything of a story lies in a room: the sheet and, on it, every
/// card's box (by its place), each row's tab height, the window and strip,
/// the threads, the sentence, and who may have moved your card with the
/// words under them; and whether it fits without scrolling.
class StoryPlan {
  StoryPlan._({
    required this.sheet,
    required this.cards,
    required this.headers,
    required this.window,
    required this.strip,
    required this.threads,
    required this.slip,
    required this.movers,
    required this.moverWindow,
    required this.moved,
    required this.size,
    required this.fits,
  });

  final Rect sheet;
  final List<(StoryRef, Rect)> cards;
  final List<double> headers;
  final double window;
  final double strip;
  final List<(TwineRoute, TwineKind, bool)> threads;
  final Rect slip;
  final List<Rect> movers;
  final double moverWindow;

  /// The words under [movers]; null when there are none.
  final Rect? moved;
  final Size size;
  final bool fits;

  /// The sentence's words: the body's, names in the names' face.
  static TextSpan sentence(BuildContext context, NightStory story, Color ink) {
    final type = context.skin.typography;
    return TextSpan(
      style: type.body.copyWith(color: ink),
      children: [
        for (final part in story.line.parts)
          TextSpan(
            text: part.text,
            style: part.name ? type.name.copyWith(color: ink) : null,
          ),
      ],
    );
  }

  /// The words under who may have moved your card.
  static TextSpan movedWords(BuildContext context, Color ink) => TextSpan(
    text: NightStoryCopy.moved,
    style: context.skin.typography.body.copyWith(color: ink),
  );

  static Size _measure(
    InlineSpan span,
    TextScaler scaler, {
    double maxWidth = double.infinity,
  }) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      textAlign: TextAlign.center,
    )..layout(maxWidth: maxWidth);
    final size = painter.size;
    painter.dispose();
    return size;
  }

  static int _lines(InlineSpan span, TextScaler scaler, double maxWidth) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: maxWidth);
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return lines;
  }

  /// The width of [span]'s widest word: narrower, a word (a name) is broken.
  static double _widestWord(InlineSpan span, TextScaler scaler) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final width = painter.minIntrinsicWidth;
    painter.dispose();
    return width;
  }

  static double _gap(NightStory story, int row) {
    for (final link in story.links) {
      if (link.from.row == row && link.to.row == row) {
        return StoryMetrics.acrossGap;
      }
    }
    return story.rows[row].length > 2
        ? StoryMetrics.manyGap
        : StoryMetrics.pairGap;
  }

  static bool _tradedWithYou(NightStory story, int row) => story.links.any(
    (l) =>
        l.kind == StoryLinkKind.swap &&
        l.from == NightStory.youRef &&
        l.to.row == row,
  );

  /// Under [row]: room for a thread where one crosses to the next.
  static double _under(NightStory story, int row, _Air air) =>
      story.links.any((l) => l.from.row <= row && l.to.row > row)
      ? air.thread
      : air.rows;

  /// How many times a story has been laid out (the words measured and the
  /// size found): a test counts it to see that a clock's tick does none.
  @visibleForTesting
  static int layouts = 0;

  /// The width the sheet leaves its words and cards in a room [width] wide.
  static double _innerOf(double width, _Air air) =>
      width - 2 * Space.sm - 2 * air.side;

  /// The size of [story]'s sentence in a room [width] wide.
  static Size slipOf(BuildContext context, NightStory story, double width) =>
      _slipOf(context, story, width, _Air.tight);

  static Size _slipOf(
    BuildContext context,
    NightStory story,
    double width,
    _Air air,
  ) => _evened(
    sentence(context, story, context.ground.text),
    MediaQuery.textScalerOf(context),
    math.min(_innerOf(width, air), context.skin.parts.storySlipWidest),
  );

  /// [words] at most [most] wide; wrapped, the lines are evened out: the
  /// narrowest width that keeps as many lines (no word left alone on the
  /// last) and every word whole.
  static Size _evened(InlineSpan words, TextScaler scaler, double most) {
    var text = _measure(words, scaler, maxWidth: most);
    final lines = _lines(words, scaler, most);
    if (lines > 1) {
      var low = math.max(text.width / lines, _widestWord(words, scaler));
      var high = text.width;
      while (high - low > 1) {
        final mid = (low + high) / 2;
        if (_lines(words, scaler, mid) > lines) {
          low = mid;
        } else {
          high = mid;
        }
      }
      text = _measure(words, scaler, maxWidth: high);
    }
    return Size(text.width + 1, text.height);
  }

  /// The plan of [story] in [room]: every word measured once, then the
  /// largest portrait that lets the whole fit found by halving. The sheet is
  /// as wide as the room and as tall as what is on it, in the room's middle.
  static StoryPlan of(BuildContext context, NightStory story, Size room) {
    layouts++;
    final roomy = _in(context, story, room, _Air.roomy);
    final face = roomy.window / StoryMetrics.portraitShape;
    return roomy.fits && face >= StoryMetrics.roomy
        ? roomy
        : _in(context, story, room, _Air.tight);
  }

  static StoryPlan _in(
    BuildContext context,
    NightStory story,
    Size room,
    _Air air,
  ) {
    final type = context.skin.typography;
    final scaler = MediaQuery.textScalerOf(context);
    final width = room.width;
    final inner = _innerOf(width, air);
    final nameLine = _measure(
      TextSpan(text: NightCopy.you, style: type.name),
      scaler,
    );
    final strip =
        _measure(
          TextSpan(text: NightCopy.left, style: type.tag),
          scaler,
        ).height +
        Space.xs;
    final inset = StoryCardFace.inset;
    final pad = StoryCardFace.tabPad;
    final slipSize = _slipOf(context, story, width, air);
    final movedSize = _evened(
      movedWords(context, context.ground.text),
      scaler,
      inner,
    );

    double tagOf(RoleId role) =>
        _measure(
          TextSpan(text: role.displayName, style: type.tag),
          scaler,
        ).width +
        2 * inset +
        2;

    // Per card, measured once: the least width its words need (its name's
    // and its role's), and later its tab's height at a card width (kept).
    final needs = <StoryCard, double>{};
    for (final card in story.rows.expand((row) => row)) {
      final name = _measure(
        TextSpan(text: card.label, style: type.name),
        scaler,
      ).width;
      final role = card.role == null ? 0.0 : tagOf(card.role!);
      needs[card] = math.max(name + 2 * pad, role);
    }
    double needOf(StoryCard card, double cap) => math.min(cap, needs[card]!);

    // Who may have moved your card, all as wide as the widest of their names
    // needs, or as the sheet has.
    final n = story.movers.length;
    final moverNeed = n == 0
        ? 0.0
        : math.min(
            (inner - (n - 1) * StoryMetrics.moverGap) / n,
            story.movers.map(tagOf).reduce(math.max),
          );

    final tabs = <(String, double), double>{};
    double headerOf(StoryCard card, double cardWidth) =>
        tabs.putIfAbsent((card.label, cardWidth), () {
          final lines = _measure(
            TextSpan(text: card.label, style: type.name),
            scaler,
            maxWidth: math.max(1, cardWidth - 2 * pad),
          ).height;
          return math.max(nameLine.height, lines) + Space.xs;
        });

    final rows = story.rows;
    StoryPlan at(double portrait, {required bool fits}) {
      double capOf(int i) =>
          (inner - _gap(story, i) * (rows[i].length - 1)) / rows[i].length;
      var face = portrait;
      for (final (i, _) in rows.indexed) {
        face = math.min(face, capOf(i) - 2 * inset);
      }
      face = math.max(StoryMetrics.narrowest, face);
      final window = face * StoryMetrics.portraitShape;
      final headers = <double>[];
      // Set out the rows from the sheet's top, each centred.
      final cards = <(StoryRef, Rect)>[];
      var y = air.end;
      for (final (i, row) in rows.indexed) {
        final gap = _gap(story, i);
        final widths = [
          for (final card in row)
            math.max(face + 2 * inset, needOf(card, capOf(i))),
        ];
        final header = [
          for (final (j, card) in row.indexed) headerOf(card, widths[j]),
        ].reduce(math.max);
        headers.add(header);
        final total = widths.fold(0.0, (a, b) => a + b);
        // A lone card that traded places with yours lies right under it.
        final under = i > 0 && row.length == 1 && _tradedWithYou(story, i)
            ? cards.first.$2.center.dx - total / 2
            : null;
        var x = under == null
            ? (width - total - gap * (row.length - 1)) / 2
            : math.max(Space.sm + air.side, under);
        final h = StoryCardFace.heightOf(window, header, strip);
        for (final (j, _) in row.indexed) {
          cards.add(((row: i, col: j), Rect.fromLTWH(x, y, widths[j], h)));
          x += widths[j] + gap;
        }
        y += h + (i == rows.length - 1 ? air.slip : _under(story, i, air));
      }
      Rect middle(Size size) =>
          Rect.fromLTWH((width - size.width) / 2, y, size.width, size.height);
      final slip = middle(slipSize);
      y += slipSize.height;
      final movers = <Rect>[];
      Rect? moved;
      final moverFace = math.max(
        StoryMetrics.moverLeast,
        math.min(StoryMetrics.moverWidest, face * StoryMetrics.moverShare),
      );
      final moverWindow = moverFace * StoryMetrics.portraitShape;
      if (n > 0) {
        y += air.movers;
        final w = math.max(moverFace + 2 * inset, moverNeed);
        final h = StoryCardFace.heightOf(moverWindow, inset, strip);
        var x = (width - n * w - (n - 1) * StoryMetrics.moverGap) / 2;
        for (var i = 0; i < n; i++) {
          movers.add(Rect.fromLTWH(x, y, w, h));
          x += w + StoryMetrics.moverGap;
        }
        y += h + air.moved;
        moved = middle(movedSize);
        y += movedSize.height;
      }
      final height = y + air.end;
      final down = Offset(0, math.max(air.round, (room.height - height) / 2));
      final rects = {for (final (ref, r) in cards) ref: r.shift(down)};
      return StoryPlan._(
        sheet: Rect.fromLTWH(Space.sm, down.dy, width - 2 * Space.sm, height),
        cards: [for (final (ref, _) in cards) (ref, rects[ref]!)],
        headers: headers,
        window: window,
        strip: strip,
        threads: [
          for (final l in story.links)
            ..._threads(l, rects, context.skin.parts.storyLookSag),
        ],
        slip: slip.shift(down),
        movers: [for (final r in movers) r.shift(down)],
        moverWindow: moverWindow,
        moved: moved?.shift(down),
        size: Size(width, math.max(room.height, down.dy + height + air.round)),
        fits: fits,
      );
    }

    // The largest portrait that fits: a smaller one only ever takes less
    // room, so the steps from the widest down are halved, not walked.
    final last =
        ((StoryMetrics.widest - StoryMetrics.narrowest) / StoryMetrics.step)
            .floor();
    final tried = <int, StoryPlan>{};
    StoryPlan at_(int k) => tried.putIfAbsent(
      k,
      () => at(StoryMetrics.widest - k * StoryMetrics.step, fits: true),
    );
    bool fitsAt(int k) => at_(k).sheet.bottom + air.round <= room.height;
    if (!fitsAt(last)) return at(StoryMetrics.narrowest, fits: false);
    var low = 0;
    var high = last;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (fitsAt(mid)) {
        high = mid;
      } else {
        low = mid + 1;
      }
    }
    return at_(low);
  }

  static List<(TwineRoute, TwineKind, bool)> _threads(
    StoryLink link,
    Map<StoryRef, Rect> rects,
    double lookSag,
  ) {
    const off = StoryMetrics.off;
    final a = rects[link.from]!;
    final b = rects[link.to]!;
    final across = link.from.row == link.to.row;
    TwineRoute straight(Offset p, Offset q) =>
        TwineRoute(p, Offset.lerp(p, q, 0.5)!, q);
    switch (link.kind) {
      case StoryLinkKind.look || StoryLinkKind.see:
        final head = link.kind == StoryLinkKind.look;
        final kind = TwineKind.look;
        if (across) {
          final p = Offset(a.right + off, a.center.dy);
          final q = Offset(b.left - off, b.center.dy);
          return [
            (
              TwineRoute(p, Offset.lerp(p, q, 0.5)! + Offset(0, lookSag), q),
              kind,
              head,
            ),
          ];
        }
        final p = Offset(
          a.center.dx + (b.center.dx - a.center.dx) * 0.18,
          a.bottom + off,
        );
        final q = Offset(b.center.dx, b.top - off);
        return [(straight(p, q), kind, head)];
      case StoryLinkKind.swap:
        if (across) {
          const s = Offset(0, StoryMetrics.apart);
          final p = Offset(a.right + off, a.center.dy);
          final q = Offset(b.left - off, b.center.dy);
          return [
            (straight(p - s, q - s), TwineKind.move, true),
            (straight(q + s, p + s), TwineKind.move, true),
          ];
        }
        final dx = b.center.dx - a.center.dx;
        if (dx.abs() < StoryMetrics.apart) {
          const s = StoryMetrics.apart;
          return [
            (
              straight(
                Offset(a.center.dx - s, a.bottom + off),
                Offset(b.center.dx - s, b.top - off),
              ),
              TwineKind.move,
              true,
            ),
            (
              straight(
                Offset(b.center.dx + s, b.top - off),
                Offset(a.center.dx + s, a.bottom + off),
              ),
              TwineKind.move,
              true,
            ),
          ];
        }
        // To a card off to the side: two bows, one each way.
        final p = Offset(a.center.dx, a.bottom + off);
        final q = Offset(b.center.dx, b.top - off);
        final mid = Offset.lerp(p, q, 0.5)!;
        final line = q - p;
        final normal = Offset(-line.dy, line.dx) / line.distance;
        const bend = StoryMetrics.apart;
        return [
          (TwineRoute(p, mid + normal * bend, q), TwineKind.move, true),
          (TwineRoute(q, mid - normal * bend, p), TwineKind.move, true),
        ];
    }
  }
}
