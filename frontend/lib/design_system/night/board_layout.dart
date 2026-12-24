import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show kMinInteractiveDimension;
import 'package:flutter/painting.dart';

import '../layout/space.dart';
import '../primitives/face_down_card.dart';

part 'board_layout_table.dart';

/// Where the night board's cards go on a phone. Two parts: the other
/// players' seats, in rows, and under them the band in front of the player:
/// their own card on its paper place, beside the table's three cards on
/// their strip. Worked out from the room the board has, every name at the
/// table and the text scale, never from a role or from which seat is this
/// phone's, so every phone at a table lays out the same board.
///
/// The rules, in order:
/// - Every card is on the screen; nothing scrolls. The seats' cards use the
///   height the phone gives them, up to [largest]: no dead band on a small
///   table.
/// - A name is never cut: every name is set at one size, the largest at
///   which each fits its column on one line, or on two lines broken between
///   words.
/// - Names come first: a split whose names are nearer [nameFloor] wins, at
///   it or not, however small its cards, down to [least].
/// - Where the best split still has a name under [nameFloor], a card under
///   [small] or a tap lower than [minTap], the board gives more ([_Give]),
///   a step at a time, and only while a step gains one of those: the wider
///   names take width from the narrower (also where that alone makes cards
///   under [modest] larger), larger text goes back to its own size, the gaps
///   close up, then (for a name's size alone) a tap in the band is lower
///   than a [thumb]. A board that needs none of it is never moved by it.
/// - The rows and the names settled, a card still under [smallest] takes the
///   gaps' room: they close up as far as it needs, never past a picked
///   card's lift. A board with its cards at [smallest] keeps its gaps.
/// - A card still under [sign] is too small to be one: every seat is its
///   friend's sign over the name instead, in the same rows where they fit.
///   A board where no rows hold signs with the names near their floor, the
///   band's cards at [small] and its taps as high, keeps its cards.
/// - All of that is settled once for a turn, from the room at rest ([from]).
///   A foot that grows only makes the cards or the signs smaller.
/// - The seats' rows are balanced and never leave one card alone on a row
///   (4 is 4 or 2 + 2, 7 is 4 + 3, 8 is 4 + 4, 9 is 5 + 4 or 3 + 3 + 3).
/// - Of splits whose names are as good, where none keeps every card at
///   [smallest] or larger, the one that falls least short of it; names that
///   are at the floor only by sharing columns ([near]) fall short too.
/// - Of the rest, the one with the largest cards; of two within [sameSize]
///   of each other, the one with fewer rows.
/// - A column is as wide as its card and a gap, or its widest name, and no
///   wider: the seats sit together as at a table, the rows centred.
/// - The band's four cards are one size: a seat's, or less where the
///   phone's width needs it.
/// - A tap reaches a seat's whole column and a band card's cell, at least
///   [minTap] wide where the width allows; a split that cannot give that
///   falls short like a small card.
@immutable
class BoardLayout {
  const BoardLayout._({
    required this.rows,
    required this.columns,
    required this.cardWidth,
    required this.signs,
    required this.bandCard,
    required this.bandCell,
    required this.bandHeight,
    required this.labelRoom,
    required this.seatLabelRoom,
    required this.ruleRoom,
    required this.nameSize,
    required this.nameHeights,
    required this.youNameHeight,
    required this.betweenRows,
    required this.seatTapExtra,
    required this.bandInset,
    required this.bandTapExtra,
    required this.wordScale,
    required this.used,
    required this.from,
  });

  /// Cards per row of the other players, top to bottom.
  final List<int> rows;

  /// The players' columns, row by row: the width a name has under its card.
  /// Alike, unless a name needs more to be read ([nameFloor]).
  final List<List<double>> columns;

  /// A player's card, or their sign ([signs]).
  final double cardWidth;

  /// The seats are the friends' signs, with no card ([sign]).
  final bool signs;

  /// The player's own card and the table's three, in the band.
  final double bandCard;

  /// A card's cell in the band, what a tap on it reaches: the card, or
  /// [minTap] where the card is narrower.
  final double bandCell;

  /// The band's height: the place and the strip are drawn this high.
  final double bandHeight;

  /// The room the strip's "Center" label takes above its cards (and the
  /// place leaves empty above its own, so the four cards sit level).
  final double labelRoom;

  /// The room above the first row of seats for a label (the Seer's "1
  /// player"): kept on every board, empty on most, so every role's cards
  /// sit in the same places.
  final double seatLabelRoom;

  /// The gap between the last row and the band, high enough for the rule
  /// with "or" on it (the Seer's), kept on every board.
  final double ruleRoom;

  /// The font size (before the text scale) every name is set at.
  final double nameSize;

  /// The room under a token for its name, row by row: [nameSize]'s lines
  /// (two in every row when any name wraps; where the gaps have closed up,
  /// only in a row with a name that does).
  final List<double> nameHeights;

  /// The room under the player's own card for "You": one line, whatever
  /// the table's names need (it never wraps), so a table of long names does
  /// not make the band taller than its cards need.
  final double youNameHeight;

  /// Between two rows of players, beyond what their cells reach
  /// ([seatTapExtra]).
  final double betweenRows;

  /// A tap reaches this much below a player's name: the gap under it, where
  /// the gaps have closed up and a small card alone is not a thumb high.
  final double seatTapExtra;

  /// Inside the place and the strip, above their cards.
  final double bandInset;

  /// Under the band's cards and their words, and as far as a tap on one
  /// reaches: [bandInset], or more where a small card needs it to be a
  /// [thumb] high.
  final double bandTapExtra;

  /// The most the board's words grow with the phone's text size.
  final double wordScale;

  /// The height the board takes: the rest of the room is to spare.
  final double used;

  /// This board in the same room, where the room at rest, with the lowest
  /// foot the turn has, is `rest`: whether the seats are cards or signs, their
  /// rows and the words' size are what `rest` asks for, so a foot that grows
  /// (two lines on the button, a choose not sent) only makes the cards or the
  /// signs smaller.
  final BoardLayout Function(Size rest) from;

  /// Gap between two columns of players.
  static const columnGap = Space.sm;

  /// Room a column keeps beside its card: with [columnGap], the gap between
  /// two cards of short names.
  static const seatGap = Space.lg;

  /// Gap between two rows of players: room for a picked card's lift.
  static const rowGap = Space.md;

  /// The rule between the seats and the band sits in this much of its own
  /// line and a hair.
  static const ruleSlack = 2.0;

  /// Inside the place and the strip, above and below their cards, and
  /// beside them.
  static const bandPadding = Space.sm;
  static const bandPaddingSide = Space.sm;

  /// Between the place and the strip.
  static const placeGap = Space.md;

  /// Between two of the table's cards.
  static const tableCardGap = Space.sm;

  /// The most cards in a row of players.
  static const mostPerRow = 5;

  /// The widest a seat's card gets, where a table is small and the phone is
  /// tall: the cards grow to the height the phone gives them (the mocks'
  /// 96 is where a full table of ten ends up), up to this and no further.
  /// What a phone still has to spare goes between the parts evenly.
  static const largest = 168.0;

  /// A card grown past the mocks' board card (96) leaves this much air in
  /// each gap (above the seats, between the rows, above the band), so the
  /// parts of a board never touch.
  static const breath = Space.lg;

  /// The smallest card the board would rather not draw: 60% of the mocks'
  /// player card, still a thumb's width.
  static final smallest = FaceDownSize.player.mock.width * 0.6;

  /// A seat's card narrower than this at rest is its friend's sign instead,
  /// this wide or as wide as the band's cards, up to [signMost]; smaller only
  /// while the foot is tall. A board too low for signs keeps the card.
  static const sign = 28.0;
  static const signMost = 34.0;

  /// A card narrower than this is hard to see: the gaps close up before a
  /// board draws one.
  static const small = Space.md;

  /// Under this a card is worth larger ones in columns shared by need, which
  /// cost the board nothing but their evenness.
  static const modest = Space.xl;

  /// A card is never drawn narrower than this to keep a name its size: there
  /// would be nothing left to see.
  static const least = Space.xs;

  /// Two name sizes this near each other are the same.
  static const sameName = 0.05;

  /// Two splits whose cards are within this share of each other's width are
  /// as good: the one with fewer rows is calmer.
  static const sameSize = 0.08;

  /// A split that leaves more than this much of the room's height unused in
  /// each gap (above the seats, between the rows, above the band) has a dead
  /// band; of two splits, the one without is better.
  static const deadBand = 32.0;

  /// Names are set no smaller than the reading floor for captions, as drawn
  /// (after the text scale): with large text a name grows where there is
  /// room and is set back to this where there is not.
  static const nameFloor = ReadingFloor.act;

  /// The smallest width a tap on a card reaches: its column, or its cell in
  /// the band (the platforms' 44 px target).
  static const minTap = kMinInteractiveDimension;

  /// The height a tap in the band reaches: [minTap] and a little over, so no
  /// board hangs on a pixel.
  static const thumb = minTap + Space.xxs;

  /// Text measured is laid out a hair narrower than it fits.
  static const _safety = 0.98;

  /// A card's height for its width.
  static double heightOf(double width) =>
      width * FaceDownSize.board.mock.height / FaceDownSize.board.mock.width;

  /// The band's width for its cells [card] wide.
  static double bandWidth(double card) =>
      4 * bandPaddingSide + placeGap + 4 * card + 2 * tableCardGap;

  /// Splits [seats] into [rowCount] rows, the longer ones first, as even as
  /// they go.
  static List<int> balanced(int seats, int rowCount) => [
    for (var i = 0; i < rowCount; i++)
      seats ~/ rowCount + (i < seats % rowCount ? 1 : 0),
  ];

  /// The splits of [seats] the board may use: balanced, at most
  /// [mostPerRow] to a row, never one card alone on a row of its own unless
  /// it is the only row, with one exception: three seats may stand as a pair
  /// with the third centred under it (a triangle, not an orphan), because a
  /// row of three is as wide as the phone and leaves a tall phone's height
  /// unused. It is only taken where its cards come out larger.
  static List<List<int>> splits(int seats) {
    final all = <List<int>>[];
    for (var rowCount = 1; rowCount <= seats; rowCount++) {
      final rows = balanced(seats, rowCount);
      if (rows.first > mostPerRow) continue;
      final pair = seats == triangle && rowCount == 2;
      if (rowCount > 1 && rows.last < 2 && !pair) break;
      all.add(rows);
    }
    return all;
  }

  /// The one table whose seats may stand as a pair and a centred third.
  static const triangle = 3;

  /// Names this near [nameFloor] in columns alike reach it by sharing the
  /// columns on any board: more rows would only cost the cards.
  static const near = 13.0;

  /// The board for [others] other players in [room]. [names] are every
  /// seat's name, this phone's own included (so every phone measures the
  /// same names), in [nameStyle]; [you] is the name under the player's own
  /// card; the table's [captions] are in [captionStyle]; all under
  /// [scaler]. The table's cards tilt by at most [tilt] radians. A column is
  /// [plate] wider than its widest name where the names sit on plates (dressed
  /// up: `FaceDownCard.nameBleed` each side), so neighbours' plates keep the
  /// column gap between them. A board label's paper reaches [labelBleed]
  /// above and below its words (dressed up: the skin's `backingBleed`), and
  /// the Seer's rule keeps that room, so her "or" covers no name.
  factory BoardLayout.solve({
    required int others,
    required Iterable<String> names,
    required String you,
    required Iterable<String> captions,
    required Size room,
    required TextStyle nameStyle,
    required TextStyle captionStyle,
    required TextScaler scaler,
    double tilt = 0,
    double plate = 0,
    double labelBleed = 0,
  }) {
    late final BoardLayout Function(Size rest) from;
    _Words measured(TextScaler words) {
      final captionHeight = _lineHeight(captionStyle, words);
      final ruleRoom = captionHeight + ruleSlack + 2 * labelBleed;
      return _Words(
        names: [for (final n in names) _Need.of(n, nameStyle, words)],
        you: _Need.of(you, nameStyle, words),
        nameStyle: nameStyle,
        captionHeight: captionHeight,
        ruleRoom: ruleRoom,
        scaler: words,
        // A tilted card's height: its turned box.
        turn: math.cos(tilt) + math.sin(tilt.abs()) / heightOf(1),
        plate: plate,
        from: from,
      );
    }

    late final asSet = measured(scaler);
    late final calm = measured(scaler.clamp(maxScaleFactor: 1));
    _Table table(_Give give, Size room) =>
        _Table(give.wordScale == null ? asSet : calm, room, give);

    _Kept kept(Size rest) {
      _Candidate? best;
      var chosen = _Give.nothing;
      for (final give in _Give.values) {
        final here = splits(
          others,
        ).map(table(give, rest).lay).reduce((a, b) => b.beats(a) ? b : a);
        final shares = give == _Give.columns;
        if (best == null || here.gains(best, under: shares ? modest : small)) {
          best = here;
          chosen = give;
        }
        if (best.whole && (shares || best.layout.cardWidth >= modest)) break;
      }
      final rows = best!.layout.rows;
      final cards = table(chosen, rest).cards(rows);
      final asCards = (give: chosen, rows: rows, signs: false);
      if (cards.layout.cardWidth >= sign) return asCards;

      // Signs in the same rows if they fit, else in any that has room, no tap
      // lower for them than the cards had it.
      _Kept? asSigns;
      var name = math.min(near, cards.name);
      final first = math.min(chosen.index, _Give.gaps.index);
      final last = math.max(chosen.index, _Give.gaps.index);
      for (final give in _Give.values.sublist(first, last + 1)) {
        for (final split in [rows, ...splits(others)]) {
          final here = table(give, rest).signs(split);
          if (here.layout.bandCard < small) continue;
          if (here.name > name + (asSigns == null ? -sameName : sameName)) {
            asSigns = (give: give, rows: split, signs: true);
            name = here.name;
          }
        }
      }
      return asSigns ?? asCards;
    }

    from = (rest) {
      final (:give, :rows, :signs) = kept(rest);
      BoardLayout laid(_Give give) {
        final here = table(give, room);
        if (!signs) return here.cards(rows).layout;
        final whole = here.signs(rows).layout;
        return whole.bandCard >= small
            ? whole
            : here.signs(rows, squeezed: true).layout;
      }

      // Where the words alone are too high for the room, the board gives more.
      return _Give.values
          .skip(give.index)
          .map(laid)
          .firstWhere(
            (board) => board.used <= room.height + 0.01,
            orElse: () => laid(_Give.values.last),
          );
    };
    return from(room);
  }

  static double _lineHeight(TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(style: style),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
    );
    final height = painter.preferredLineHeight;
    painter.dispose();
    return height;
  }

  static double _widthOf(String text, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
