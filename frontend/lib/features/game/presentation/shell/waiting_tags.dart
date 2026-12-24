import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/fit_line.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/paper_mark.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';

/// Who the look (04), the talk (08) or the vote (09) still waits on: the same
/// on every phone, from `/me/`'s `progress`, kept current by the `progress`
/// event. It says nothing of what anyone chose. A practice player is done at
/// once (the server plays them).
abstract final class Waiting {
  /// Where the player in [seat] is; plain when the server did not say who is
  /// done.
  static TagState stateOf(GameMe me, int seat) {
    final progress = me.progress;
    final pending = progress?.pending;
    if (progress == null || pending == null) return TagState.plain;
    if (pending.contains(seat)) return TagState.pending;
    return progress.gone.contains(seat) ? TagState.gone : TagState.done;
  }

  /// The fewest others "everyone else" is said of; one is named.
  static const _everyone = 2;

  /// Whether this phone's player is done and nobody else is.
  static bool onEveryoneElse(GameMe me) {
    final others = [
      for (final seat in me.seats)
        if (seat.id != me.playerId)
          if (stateOf(me, seat.id) case final state when state != TagState.gone)
            state,
    ];
    return stateOf(me, me.playerId) == TagState.done &&
        others.length >= _everyone &&
        others.every((state) => state == TagState.pending);
  }
}

/// How a table's [NameTag]s are set out in a room: all at one [size], in seat
/// order, the rows as even as they can be; where it saves a row, a name goes
/// up into the first row with room for it. The size is the largest up to the
/// asked one at which they all fit; never under the reading floor for names (a
/// single name wider than the room, down to the label floor). It depends on
/// the names, the room and the text size alone, never on who is done, so no
/// tag moves when one turns.
@immutable
class TagPlan {
  const TagPlan._(this.size, this.rows, this.widths);

  factory TagPlan.of(
    Skin skin,
    GameMe me, {
    required double most,
    required double width,
    required double room,
  }) {
    TagPlan at(double size) {
      final widths = {
        for (final seat in me.seats)
          seat.id: NameTag.widthOf(skin, seat.name, size: size),
      };
      return TagPlan._(size, _evenly(me.seats, widths, size, width), widths);
    }

    var plan = at(math.max(most, ReadingFloor.act));
    while (plan.size > ReadingFloor.caption) {
      final tooWide = plan._widest > width;
      final tooTall = plan.height > room && plan.size > ReadingFloor.act;
      if (!tooWide && !tooTall) break;
      final floor = tooWide ? ReadingFloor.caption : ReadingFloor.act;
      plan = at(math.max(floor, plan.size - 1));
    }
    return plan;
  }

  /// The size every name on it is drawn at.
  final double size;
  final List<List<NightSeat>> rows;

  /// Each tag's width, by seat.
  final Map<int, double> widths;

  /// Between two tags on a row and between two rows, as shares of [size]: more
  /// than the hourglass hangs over, so no sign touches another tag.
  static const _across = 0.75;
  static const _down = 0.5;

  double get gap => size * _across;

  /// How far a row's top is under the last one's.
  double get step => NameTag.heightOf(size) + size * _down;

  /// The first row's top: the room its hourglasses hang into.
  double get top => NameTag.hangOf(size).ceilToDouble();

  /// The height the whole table's tags take.
  double get height => rows.isEmpty
      ? 0
      : top + (rows.length - 1) * step + NameTag.heightOf(size);

  double get _widest => widths.values.fold(0, math.max);

  double rowWidth(Iterable<NightSeat> row) =>
      row.fold(-gap, (w, seat) => w + widths[seat.id]! + gap);

  /// [seats] on as few rows as [width] allows, then on the same number of the
  /// narrowest rows that hold them.
  static List<List<NightSeat>> _evenly(
    List<NightSeat> seats,
    Map<int, double> widths,
    double size,
    double width,
  ) {
    List<List<NightSeat>> packed(double limit, {required bool up}) {
      final rows = <List<NightSeat>>[];
      final used = <double>[];
      for (final seat in seats) {
        final wide = widths[seat.id]!;
        final row = used.indexWhere(
          (across) => across + size * _across + wide <= limit,
          up || used.isEmpty ? 0 : used.length - 1,
        );
        if (row < 0) {
          rows.add([seat]);
          used.add(wide);
        } else {
          rows[row].add(seat);
          used[row] += size * _across + wide;
        }
      }
      return rows;
    }

    final up = packed(width, up: true).length < packed(width, up: false).length;
    var rows = packed(width, up: up);
    for (var limit = width; limit > 0; limit -= Space.xs) {
      final narrower = packed(limit, up: up);
      if (narrower.length > rows.length) break;
      rows = narrower;
    }
    return rows;
  }
}

/// A [TagPlan] kept while what it was made for is the same: a `progress` event
/// measures no name again.
class TagPlanner {
  (List<String>, List<int>, List<TextStyle>, double, double, double)? _for;
  late TagPlan _plan;

  /// [me]'s table with names at most [most] tall (the phone's text size not
  /// yet in it), in [width] by [room].
  TagPlan plan(
    BuildContext context,
    GameMe me, {
    required double most,
    required double width,
    required double room,
  }) {
    final drawn = MediaQuery.textScalerOf(context).scale(most);
    final names = [for (final seat in me.seats) seat.name];
    final ids = [for (final seat in me.seats) seat.id];
    final styles = NameTag.stylesOf(context.skin);
    final last = _for;
    if (last != null &&
        listEquals(last.$1, names) &&
        listEquals(last.$2, ids) &&
        listEquals(last.$3, styles) &&
        last.$4 == drawn &&
        last.$5 == width &&
        last.$6 == room) {
      return _plan;
    }
    _for = (names, ids, styles, drawn, width, room);
    return _plan = TagPlan.of(
      context.skin,
      me,
      most: drawn,
      width: width,
      room: room,
    );
  }
}

/// 08: every player's name on the board, each in one place all through the
/// talk: bright with the hourglass while still to go, pressed flat and dim
/// once ready, torn and dark with "Left" for one who left ([NameTag]). Plain
/// when the server did not say who is ready.
class BoardTags extends StatelessWidget {
  const BoardTags({super.key, required this.me, required this.plan});

  final GameMe me;
  final TagPlan plan;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: plan.top),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: plan.step - NameTag.heightOf(plan.size),
      children: [
        for (final row in plan.rows)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: plan.gap,
            children: [
              for (final seat in row)
                NameTag(
                  key: ValueKey(seat.id),
                  name: seat.name,
                  token: seat.token,
                  size: plan.size,
                  you: seat.id == me.playerId,
                  state: Waiting.stateOf(me, seat.id),
                ),
            ],
          ),
      ],
    ),
  );
}

/// 04: under the count, a small tag for each player still to look, yours too;
/// when it is everyone but you, one line says so. The room is the whole
/// table's from the first frame, so the card above never changes size. A tag
/// keeps its row: one who is done fades where they are and the rest of that
/// row close up, once and slowly.
class WaitingTags extends StatefulWidget {
  const WaitingTags(this.me, {super.key, required this.planner});

  final GameMe me;

  /// The screen's, which asks it for [heightOf] too.
  final TagPlanner planner;

  /// Whether there is anything to draw: the server said who is still to go.
  static bool shows(GameMe me) => me.progress?.pending != null;

  /// The most of the page's height the tags take before their names are set
  /// smaller.
  static const share = 0.2;

  static TagPlan _planOf(
    BuildContext context,
    GameMe me,
    TagPlanner planner,
    double width,
  ) => planner.plan(
    context,
    me,
    most: ReadingFloor.act,
    width: width - 2 * NameTag.hangOf(ReadingFloor.act),
    room: MediaQuery.sizeOf(context).height * share,
  );

  /// The height they take in [width], whoever is done.
  static double heightOf(
    BuildContext context,
    GameMe me,
    TagPlanner planner,
    double width,
  ) => math.max(
    _planOf(context, me, planner, width).height,
    _lineHeight(context),
  );

  static double _lineHeight(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: _EveryoneElse.styleOf(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return math.max(height, PaperMarkCorner.size).ceilToDouble();
  }

  @override
  State<WaitingTags> createState() => _WaitingTagsState();
}

class _WaitingTagsState extends State<WaitingTags> {
  TagPlan? _last;

  /// Where each tag drawn so far is, or was when its player finished.
  var _places = <int, Offset>{};

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final me = widget.me;
      final plan = WaitingTags._planOf(
        context,
        me,
        widget.planner,
        box.maxWidth,
      );
      // A new phone or text size puts every tag in its place at once.
      final still = !identical(plan, _last);
      _last = plan;
      if (still) _places = {};
      final everyone = Waiting.onEveryoneElse(me);
      final waiting = everyone ? <int>{} : _place(me, plan, box.maxWidth);
      final fade = Motion.within(context, Motion.settle);
      return SizedBox(
        width: box.maxWidth,
        height: WaitingTags.heightOf(context, me, widget.planner, box.maxWidth),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final seat in me.seats)
              if (_places[seat.id] case final at?)
                AnimatedPositioned(
                  key: ValueKey(seat.id),
                  duration: still ? Duration.zero : fade,
                  curve: Motion.curve,
                  left: at.dx,
                  top: at.dy,
                  child: _fading(
                    fade,
                    waiting.contains(seat.id)
                        ? NameTag(
                            name: seat.name,
                            token: seat.token,
                            size: plan.size,
                            you: seat.id == me.playerId,
                            state: TagState.pending,
                          )
                        : null,
                  ),
                ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: _fading(fade, everyone ? const _EveryoneElse() : null),
            ),
          ],
        ),
      );
    },
  );

  /// Puts every tag still to go in its place and says whose they are; the
  /// others keep the place they had.
  Set<int> _place(GameMe me, TagPlan plan, double width) {
    final waiting = <int>{};
    var top = plan.top;
    for (final row in plan.rows) {
      final here = [
        for (final seat in row)
          if (Waiting.stateOf(me, seat.id) == TagState.pending) seat,
      ];
      if (here.isEmpty) continue;
      var left = (width - plan.rowWidth(here)) / 2;
      for (final seat in here) {
        _places[seat.id] = Offset(left, top);
        waiting.add(seat.id);
        left += plan.widths[seat.id]! + plan.gap;
      }
      top += plan.step;
    }
    return waiting;
  }

  static Widget _fading(Duration fade, Widget? child) => AnimatedSwitcher(
    duration: fade,
    switchInCurve: Motion.curve,
    switchOutCurve: Motion.curve,
    child: child ?? const SizedBox.shrink(),
  );
}

/// "Waiting on everyone else", the hourglass before it.
class _EveryoneElse extends StatelessWidget {
  const _EveryoneElse();

  static TextStyle styleOf(BuildContext context) =>
      context.skin.typography.body.copyWith(color: context.ground.text);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: Space.sm,
    children: [
      const WaitingMark(size: PaperMarkCorner.size),
      Flexible(
        child: FitLine(CommonCopy.everyoneElse, style: styleOf(context)),
      ),
    ],
  );
}
