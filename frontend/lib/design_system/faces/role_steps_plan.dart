import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../primitives/fit_line.dart';
import '../skin/skin.dart';
import '../skin/skin_type.dart';
import '../skin/werewolf_portrait.dart';
import '../models/role.dart';
import 'role_steps.dart';
import 'step_places.dart';
import 'step_rows.dart';

/// Where everything on a role's card goes (`RoleStepsCard` draws it), from the
/// words as they measure, kept ([KeptMeasures]) from when the card was dealt.
///
/// The portrait is a card with its art whole, as wide as the height and the
/// words beside it allow. Short of room, in this order: the type steps down
/// to the reading floor, the portrait gives up width, the words go under the
/// portrait and its picture, and last, on a phone with large text, the text
/// is set only as large as the whole card holds. Nothing is cut and nothing
/// slides.
@immutable
class RoleStepsPlan {
  const RoleStepsPlan._({
    required this.size,
    required this.placed,
    required this.scale,
    required this.type,
    required this.nameStrip,
    required this.markStrip,
    required this.portraitStrip,
  });

  /// The plan of [steps] in [room] (its height infinite: as tall as it
  /// needs), at [scaler] (null: this place's text size).
  factory RoleStepsPlan.of(
    BuildContext context,
    RoleSteps steps,
    Size room, {
    TextScaler? scaler,
  }) {
    final type = context.skin.typography;
    final scale = (scaler ?? MediaQuery.textScalerOf(context)).scale(1);
    final direction = Directionality.of(context);
    final art = context.roleArt(steps.role).pixels.aspectRatio;
    return KeptMeasures.of((
      #roleSteps,
      steps,
      room,
      type,
      scale,
      direction,
      art,
    ), () => _Planner(steps, room, type, direction, art).best(scale));
  }

  final Size size;
  final List<Placed> placed;

  /// The text size it is set at.
  final double scale;
  final StepType type;

  /// The strip over the art of a small card with a player's name, of one with
  /// "Player" or "You", and of the portrait.
  final double nameStrip;
  final double markStrip;
  final double portraitStrip;

  double stripOf(String label) =>
      labelHow(label) == StepWords.mark ? markStrip : nameStrip;

  static StepWords labelHow(String label) =>
      label == RoleCopy.player || label == NightCopy.you
      ? StepWords.mark
      : StepWords.card;

  /// The paper of the portrait, and of a center card, round its art.
  static const portraitRim = 5.0;
  static const centerRim = 2.0;

  /// How far in a card's words are: a player's name; "Player" or "You".
  static const stripPad = 5.0;
  static const markPad = 3.0;

  /// The ribbon on a card that dies: its width, how far it hangs over the
  /// card's right and top edges, and what the name leaves it.
  static const ribbon = 18.0;
  static const ribbonOver = Offset(12, 5);
  static const ribbonRoom = 5.0;

  /// Between the ribbon and what is over it.
  static const ribbonClear = Space.xs;

  /// Between two of the center cards.
  static const centerGap = 3.0;

  /// The role's name, of the card's height, between the skin's headline and
  /// its hero size: one size for every role.
  static const nameShare = 0.063;

  /// The art of a card whose name stands beside it.
  static const asideArt = 20.0;

  static const look = Size(24, 12);
  static const swap = Size(28, 16);
}

class _Planner {
  _Planner(this.steps, this.room, this.skin, this.direction, this.artShape);

  final RoleSteps steps;
  final Size room;
  final SkinType skin;
  final TextDirection direction;

  /// A role's art, width over height.
  final double artShape;

  double scale = 1;
  StepType type = StepType.large;

  /// How large the whole is drawn: under 1 it is laid out in more room.
  double fit = 1;

  double get width => room.width / fit;
  double get height => room.height / fit;

  /// The portrait's width, as shares of the card's: at most; what it keeps
  /// while the type can still step down; less; the least beside words; the
  /// least of all; and the most where the card is as tall as it likes.
  static const _most = 0.6;
  static const _good = 0.42;
  static const _fair = 0.35;
  static const _least = 0.27;
  static const _smallest = 0.22;
  static const _free = 0.42;

  /// The least portrait on any phone, its art large enough to tell a face.
  static const _face = 56.0 + 2 * RoleStepsPlan.portraitRim;

  /// The least of the card's width the words beside the portrait keep.
  static const _column = 0.36;

  /// The least of its size a name is set at before its tag goes under it.
  static const _nameLeast = 0.6;

  /// The most a small card's art grows to fill it, and what the portrait and
  /// the text give up at a time.
  static const _artMost = 1.2;
  static const _step = 4.0;
  static const _scaleStep = 0.05;
  static const _fitStep = 0.02;
  static const _fitLeast = 0.5;

  /// The ways to set it, the best first: the type, the least portrait, and
  /// whether the words go under it.
  static const _ways = [
    (StepType.large, _good, false),
    (StepType.regular, _good, false),
    (StepType.large, _fair, false),
    (StepType.compact, _good, false),
    (StepType.least, _good, false),
    (StepType.compact, _fair, false),
    (StepType.least, _fair, false),
    (StepType.compact, _least, false),
    (StepType.least, _least, false),
    (StepType.least, _smallest, false),
    (StepType.least, _least, true),
    (StepType.least, _smallest, true),
  ];

  /// The best plan at the largest text size, [asked] at most, that is in the
  /// room. Less text or portrait never takes more height: found by halves.
  RoleStepsPlan best(double asked) {
    final sizes = [
      for (var s = asked; s > 1; s -= _scaleStep) s,
      math.min(asked, 1.0),
    ];
    var low = 0, high = sizes.length;
    while (low < high) {
      // The size asked for first: the one nearly every phone has.
      final middle = high == sizes.length && low == 0 ? 0 : (low + high) ~/ 2;
      scale = sizes[middle];
      _way() == null ? low = middle + 1 : high = middle;
    }
    if (low < sizes.length) {
      scale = sizes[low];
      final (kind, least, under) = _way()!;
      type = kind;
      return _widest(least, under: under);
    }
    // Too tall even so: the whole is set smaller.
    scale = sizes.last;
    for (fit = 1 - _fitStep; fit > _fitLeast; fit -= _fitStep) {
      if (_way() case (final kind, final least, final under)?) {
        type = kind;
        return _widest(least, under: under);
      }
    }
    type = StepType.least;
    return _draw(_smallest * width, under: true, force: true)!;
  }

  bool _fits(RoleStepsPlan? plan) => plan != null && plan.size.height <= height;

  /// The first of [_ways] that is in the room with its least portrait.
  (StepType, double, bool)? _way() {
    for (final way in _ways) {
      final (kind, least, under) = way;
      type = kind;
      if (under && least == _smallest && !steps.act.any(_aside)) continue;
      if (_fits(_draw(least * width, under: under))) return way;
    }
    return null;
  }

  /// The widest portrait, [least] at least, with which the whole is in the
  /// room.
  RoleStepsPlan _widest(double least, {required bool under}) {
    final most = room.height.isFinite ? _most : _free;
    var low = 0, high = ((most - least) * width / _step).floor();
    var best = _draw(least * width, under: under)!;
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      final plan = _draw(least * width + middle * _step, under: under);
      if (_fits(plan)) {
        best = plan!;
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return best;
  }

  SetWords _words(
    String words,
    StepWords how, {
    bool line = false,
    double size = 1,
  }) => SetWords(
    TextSpan(text: words, style: type.style(how, skin)),
    scaler: TextScaler.linear(scale * size),
    direction: direction,
    maxLines: line ? 1 : null,
  );

  double _wide(String words, StepWords how) =>
      _words(words, how, line: true).width.ceilToDouble();

  double _line(StepWords how, {double size = 1}) =>
      _words(NightCopy.you, how, size: size).lineHeight.ceilToDouble();

  double _stripOf(StepWords how) => _line(how) + Space.xxs;
  double get _portraitStrip => _line(StepWords.word) + Space.xs;

  double _portraitTall(double wide) =>
      _portraitStrip +
      (wide - 2 * RoleStepsPlan.portraitRim) / artShape +
      RoleStepsPlan.portraitRim;

  double _labelWide(String label, {bool dead = false}) {
    final how = RoleStepsPlan.labelHow(label);
    return _wide(label, how) +
        2 *
            (how == StepWords.mark
                ? RoleStepsPlan.markPad
                : RoleStepsPlan.stripPad) +
        (dead ? RoleStepsPlan.ribbonRoom : 0);
  }

  /// A small card. The art of "Player" and "You" fills a card as wide as
  /// "Player" asks for, or nearly, so the two are one size and neither has a
  /// wide frame.
  Size _cardSize(String label, {bool dead = false}) {
    final how = RoleStepsPlan.labelHow(label);
    final art = how == StepWords.mark
        ? (_labelWide(RoleCopy.player) - 2 * type.rim).clamp(
            type.art,
            type.art * _artMost,
          )
        : type.art;
    return Size(
      math.max(art + 2 * type.rim, _labelWide(label, dead: dead)),
      (_stripOf(how) + art / artShape + type.rim).ceilToDouble(),
    );
  }

  Size _sizeOf(StepPiece piece, double room, {required bool squeeze}) {
    switch (piece) {
      case LookPiece():
        return RoleStepsPlan.look;
      case SwapPiece():
        return RoleStepsPlan.swap;
      case MoonPiece():
        return Size.square(type.moon);
      case WordPiece(:final word):
        final size = _words(word, StepWords.word).sizeIn(room);
        return Size(size.width.ceilToDouble() + 1, size.height.ceilToDouble());
      case CardPiece(:final label, :final dead):
        final size = _aside(piece)
            ? _asideSize(label)
            : _cardSize(label, dead: dead);
        return squeeze ? Size(math.min(size.width, room), size.height) : size;
      case CenterPiece():
        const rims = 2 * RoleStepsPlan.centerRim;
        return Size(
          (type.center + rims) * 3 + RoleStepsPlan.centerGap * 2,
          type.center / artShape + rims,
        );
    }
  }

  /// In the least type a name much wider than its art stands beside it, so
  /// three partners with long names take three lines, not three cards.
  bool _aside(StepPiece piece) =>
      piece is CardPiece &&
      type == StepType.least &&
      RoleStepsPlan.labelHow(piece.label) == StepWords.card &&
      _wide(piece.label, StepWords.card) > 2 * type.art;

  Size _asideSize(String label) => Size(
    RoleStepsPlan.asideArt +
        _wide(label, StepWords.card) +
        2 * type.rim +
        2 * RoleStepsPlan.stripPad,
    RoleStepsPlan.asideArt / artShape + 2 * type.rim,
  );

  /// The picture in [room], and its height ([StepRows]).
  (List<PlacedPiece>, double)? _picture(double room, {required bool squeeze}) =>
      StepRows.place(
        [
          for (final piece in steps.act)
            (piece, _sizeOf(piece, room, squeeze: squeeze)),
        ],
        room: room,
        most: width - math.max(_smallest * width, _face) - Space.md,
        back: Space.sm,
        squeezed: squeeze,
        aside: _aside,
      );

  static StepWords _how(String line) =>
      line == RoleCopy.sleep ? StepWords.sleep : StepWords.line;

  /// A step's words into [placed] from [at], [room] wide; where they end.
  double _part(
    List<Placed> placed,
    String label,
    List<String> lines,
    Offset at,
    double room,
  ) {
    var top = at.dy;
    void set(String words, StepWords how) {
      final text = _words(words, how);
      final tall = text.sizeIn(room).height.ceilToDouble();
      // No paragraph ends on one word alone; a hair over the measured width,
      // so it is laid out as measured.
      final wide = text.ask((
        #balanced,
        room,
      ), (painter) => FitWords.widowFreeWidth(painter, room));
      placed.add(
        PlacedWords(
          Rect.fromLTWH(at.dx, top, math.min(room, wide + 0.5), tall),
          words,
          how,
        ),
      );
      top += tall;
    }

    set(label, StepWords.label);
    for (final (i, line) in lines.indexed) {
      top += i == 0 ? Space.hairline : Space.xxs;
      set(line, _how(line));
    }
    return top;
  }

  /// The size the role's name is set at, of its style as [scale] and [fit]
  /// leave it: one size for every role in a [room].
  double get _nameSize {
    final hero = skin.heroRole.fontSize!;
    if (!room.height.isFinite) return 1;
    final wanted = (room.height * RoleStepsPlan.nameShare).clamp(
      skin.headline.fontSize!,
      hero,
    );
    return wanted / (hero * scale * fit);
  }

  /// "You are now", the name and the tag.
  (List<Placed>, double) _head() {
    final placed = <Placed>[];
    var top = 0.0;
    if (steps.over case final over?) {
      final tall = _line(StepWords.over);
      placed.add(
        PlacedWords(Rect.fromLTWH(0, 0, width, tall), over, StepWords.over),
      );
      top = tall + Space.hairline;
    }
    final tag = Size(
      _wide(steps.text.tag, StepWords.over) + 2 * Space.smPlus + 1,
      _line(StepWords.over) + 2 * Space.xs,
    );
    final words = steps.role.displayName;
    final size = _nameSize;
    final nameTall = _line(StepWords.name, size: size);
    final wide = _wide(words, StepWords.name) * size + 1;
    final beside = width - tag.width - Space.sm;
    final apart = beside < wide * _nameLeast;
    final row = apart ? nameTall : math.max(nameTall, tag.height);
    placed.add(
      PlacedWords(
        Rect.fromLTWH(
          0,
          top + (row - nameTall) / 2,
          apart ? width : beside,
          nameTall,
        ),
        words,
        StepWords.name,
        size: size * math.min(1, (apart ? width : beside) / wide),
      ),
    );
    final tagTop = apart ? top + row + Space.xxs : top + (row - tag.height) / 2;
    placed.add(PlacedTag(Offset(width - tag.width, tagTop) & tag));
    return (placed, apart ? tagTop + tag.height : top + row);
  }

  /// The portrait [p] wide, the picture beside it, and tonight's words beside
  /// or [under] them; null where they have no room.
  (List<Placed>, double)? _act(
    double p, {
    required bool under,
    required bool force,
  }) {
    final night = steps.text.night;
    final x = p + Space.md;
    final side = width - x;
    if (!under) {
      final widest = [
        _wide(night.label, StepWords.label),
        for (final line in night.lines)
          _words(line, _how(line)).widestWord.ceilToDouble(),
      ].reduce(math.max);
      if (side < math.max(widest, _column * width)) return null;
    }
    final picture = _picture(side, squeeze: force);
    if (picture == null) return null;
    final (pieces, tall) = picture;
    final portrait = _portraitTall(p);
    final placed = <Placed>[
      PlacedPortrait(Rect.fromLTWH(0, 0, p, portrait)),
      for (final piece in pieces) piece.moved(x, 0),
    ];
    final end = _part(
      placed,
      night.label,
      night.lines,
      under
          ? Offset(0, math.max(portrait, tall) + Space.xs)
          : Offset(x, pieces.isEmpty ? 0 : tall + Space.xs),
      under ? width : side,
    );
    return (placed, math.max(portrait, end));
  }

  /// A small card at the left and its words beside it. The ribbon on a card
  /// that dies is clear of the row over it.
  (List<Placed>, double) _row(
    CardPiece card,
    String label,
    List<String> lines,
  ) {
    final size = _cardSize(card.label, dead: card.dead);
    final over = card.dead
        ? RoleStepsPlan.ribbonOver.dy + RoleStepsPlan.ribbonClear
        : 0.0;
    final left =
        _cardSize(RoleCopy.player, dead: true).width +
        RoleStepsPlan.ribbonOver.dx +
        math.min(type.gap, Space.sm);
    final words = <Placed>[];
    final end = _part(words, label, lines, Offset(left, 0), width - left);
    final tall = math.max(end, size.height + over);
    final top = math.max(over, ((tall - size.height) / 2).floorToDouble());
    return (
      [
        PlacedPiece(Offset(0, top) & size, card),
        for (final one in words) one.down(((tall - end) / 2).floorToDouble()),
      ],
      tall,
    );
  }

  RoleStepsPlan? _draw(double p, {required bool under, bool force = false}) {
    final text = steps.text;
    final wide = math.max(p, _face).ceilToDouble();
    final act = _act(wide, under: under, force: force);
    if (act == null) return null;
    final morning = <Placed>[];
    final morningTall = _part(
      morning,
      text.morning.label,
      text.morning.lines,
      Offset.zero,
      width,
    );
    final parts = [
      _head(),
      act,
      if (text.vote case final vote?)
        _row(RoleSteps.voteCard, vote.label, vote.lines),
      _row(steps.winCard, text.wins.label, text.wins.lines),
      (morning, morningTall),
    ];
    final least =
        parts.fold(0.0, (sum, part) => sum + part.$2) +
        type.gap * (parts.length - 1);
    // What the portrait could not take goes between the parts.
    final spare = room.height.isFinite ? math.max(0.0, height - least) : 0.0;
    final gap = type.gap + spare ~/ (parts.length - 1);
    final placed = <Placed>[];
    var top = 0.0;
    for (final (part, tall) in parts) {
      placed.addAll([for (final one in part) one.down(top)]);
      top += tall + gap;
    }
    if (text.vote != null && !under) {
      final from = placed.whereType<PlacedPortrait>().single.at;
      final to = placed
          .whereType<PlacedPiece>()
          .firstWhere((one) => one.piece == RoleSteps.voteCard)
          .at;
      placed.add(
        PlacedThread(Rect.fromLTRB(to.left, from.bottom, to.right, to.top)),
      );
    }
    return RoleStepsPlan._(
      size: Size(width, least + spare),
      placed: placed,
      scale: scale,
      type: type,
      nameStrip: _stripOf(StepWords.card),
      markStrip: _stripOf(StepWords.mark),
      portraitStrip: _portraitStrip,
    );
  }
}
