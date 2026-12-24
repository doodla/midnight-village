import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../copy/copy.dart';
import 'role.dart';

// A swap of the night as plain words, and how it lies in a width: what
// `SwapSlip` and `CardChain` draw. Pure, so a layout can know their heights
// before anything is drawn.

/// One end of a swap: a player by name, or a middle card.
@immutable
class SwapEnd {
  const SwapEnd.player(String this.name);
  const SwapEnd.middle() : name = null;

  /// The player's name; null for a middle card.
  final String? name;

  String get words => name ?? EndCopy.middleCard;

  @override
  bool operator ==(Object other) => other is SwapEnd && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// What a [SwapSlip] says, as plain words: [role] did it, [doer] by name, and
/// the [ends] whose cards changed one over the other, in the order the night's
/// line names them. No ends: nobody moved the card.
@immutable
class SwapWords {
  const SwapWords({
    required RoleId this.role,
    required this.doer,
    required SwapEnd first,
    required SwapEnd second,
    this.spoken,
  }) : _first = first,
       _second = second;

  const SwapWords.stayed()
    : role = null,
      doer = null,
      _first = null,
      _second = null,
      spoken = null;

  /// The role that did it; null when nobody moved the card.
  final RoleId? role;

  /// Who did it; null when they are one of the two [ends], whose name is
  /// already there. The caller says so: two players may share a name.
  final String? doer;
  final SwapEnd? _first;
  final SwapEnd? _second;

  /// What a screen reader says for the row; its words where null.
  final String? spoken;

  List<SwapEnd> get ends => [?_first, ?_second];
}

/// How a [SwapSlip] lies in a width: which words stand on which line. The
/// part draws itself from it, and a screen that must know the slip's height
/// before it is drawn reads the same.
@immutable
class SwapFit {
  const SwapFit._(this.doer, this.ends, this.beside, this.height, [this.width]);

  /// [words] in [room] (the paper's width), a name [nameLine] tall and as wide
  /// as [measure] says. A name too long for its place breaks between its words
  /// and the slip grows taller; only a single word wider than the whole place
  /// is set smaller.
  factory SwapFit.of(
    SwapWords words, {
    required double room,
    required double nameLine,
    required double Function(String text) measure,
  }) {
    final inner = room - 2 * across - face.width - gap;
    List<String> broken(String text, double width) {
      final lines = <String>[];
      for (final word in text.split(' ')) {
        final longer = lines.isEmpty ? word : '${lines.last} $word';
        if (lines.isNotEmpty && measure(longer) <= width) {
          lines.last = longer;
        } else {
          lines.add(word);
        }
      }
      return lines;
    }

    SwapFit fit(List<String> doer, List<List<String>> ends, bool beside) {
      final parts = ends.length - 1 + (beside || doer.isEmpty ? 0 : 1);
      final air = ends.any((e) => e.length > 1) ? parts * between : 0;
      final rows = ends.fold(0, (n, e) => n + e.length);
      final lines = beside ? math.max(rows, doer.length) : rows + doer.length;
      return SwapFit._(
        doer,
        ends,
        beside,
        math.max(face.height, lines * nameLine + air) + 2 * down,
      );
    }

    if (words.ends.isEmpty) {
      final lines = broken(EndCopy.cardStayed, room - 2 * across);
      return SwapFit._(
        lines,
        const [],
        false,
        lines.length * nameLine + 2 * quietDown,
        math.min(room, 2 * across + lines.map(measure).reduce(math.max) + 1),
      );
    }
    const pair = arrows + apart;
    final said = words.doer;
    final whole = [for (final e in words.ends) measure(e.words)];
    final widest = whole.reduce(math.max);
    if (said != null && measure(said) + gap + pair + widest <= inner) {
      return fit(
        [said],
        [
          for (final e in words.ends) [e.words],
        ],
        true,
      );
    }
    return fit(said == null ? const [] : broken(said, inner), [
      for (final e in words.ends) broken(e.words, inner - pair),
    ], false);
  }

  static const face = Size(27, 36);

  /// The paper either side of what it holds, and over and under it.
  static const across = 8.0;
  static const down = 4.0;

  /// Over and under the quiet words of a card that stayed.
  static const quietDown = 2.0;

  /// The pair of arrows, how far they stand from the names, and how far the
  /// face and the doer stand from what is beside them.
  static const arrows = 14.0;
  static const apart = 6.0;
  static const gap = 8.0;

  /// The air between one name and the next when an end breaks over lines:
  /// which line is whose.
  static const between = 8.0;

  /// The doer's name in lines; empty when it is not printed. With no [ends]:
  /// the words that the card stayed.
  final List<String> doer;

  final List<List<String>> ends;

  /// Whether an end breaks over lines.
  bool get broken => ends.any((e) => e.length > 1);

  /// The doer stands beside the arrows, not above them.
  final bool beside;
  final double height;

  /// The paper's own width when it is only as wide as its words; null: as
  /// wide as it is given.
  final double? width;
}

/// How a [CardChain] lies in a width.
@immutable
class ChainFit {
  const ChainFit._(this.shown, this.widths, this.strip, this.bare);

  /// The cards [held], first to last, in [room]. Every card with its role
  /// where they fit; else the ones between the first and the last as faces
  /// alone; else the first and the last only.
  factory ChainFit.of(
    List<RoleId> held, {
    required double room,
    required double roleLine,
    required double Function(String text) measure,
  }) {
    final tall = math.max(leastStrip, roleLine + 2);
    double wide(RoleId r) =>
        math.max(least, measure(r.displayName) + 2 * stripPad + 2);
    double total(List<double> w) =>
        w.fold(0.0, (a, b) => a + b) + link * (w.length - 1);
    final all = [for (final r in held) wide(r)];
    if (total(all) <= room) return ChainFit._(held, all, tall, false);
    final bare = [
      for (final (i, w) in all.indexed)
        i == 0 || i == held.length - 1 ? w : least,
    ];
    if (total(bare) <= room) return ChainFit._(held, bare, tall, true);
    final ends = [all.first, all.last];
    final over = total(ends) > room
        ? (room - link) / (total(ends) - link)
        : 1.0;
    return ChainFit._(
      [held.first, held.last],
      [for (final w in ends) w * over],
      tall,
      false,
    );
  }

  static const portrait = 40.0;
  static const least = 48.0;

  /// The arrow from a card to the next.
  static const link = 16.0;

  /// A small card's paper round its portrait and its role (`BoardCard`'s).
  static const inset = 4.0;
  static const leastStrip = 17.0;
  static const stripPad = 5.0;

  /// How much of the portrait's foot the role lies over.
  static const _over = 7.0;

  final List<RoleId> shown;
  final List<double> widths;

  /// How tall the role's strip is, and the whole card.
  final double strip;
  double get height => inset + portrait * 3 / 4 - _over + strip + 1;

  /// The cards between the first and the last show no role.
  final bool bare;
}
