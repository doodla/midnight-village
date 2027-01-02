import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/foot_row.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/paper_piece.dart';
import '../../../../design_system/skin/dress.dart';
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
}

/// How players' [NameTag]s are set out in a room: all at one [size], the rows
/// filled in seat order and as even as they can be; where it saves a row, a
/// short name goes up into the first row with room for it, out of its turn. The
/// size is the largest up to the asked one at which they all fit; never under
/// the reading floor for names (a single name wider than the room, down to the
/// label floor). It depends on the names, the room and the text size alone,
/// never on who is done, so no tag moves when one turns.
@immutable
class TagPlan {
  const TagPlan._(this.size, this.rows, this.widths);

  factory TagPlan.of(
    Skin skin,
    List<NightSeat> seats, {
    required double most,
    required double width,
    required double room,
  }) {
    TagPlan at(double size) {
      final widths = {
        for (final seat in seats)
          seat.id: NameTag.widthOf(skin, seat.name, size: size),
      };
      return TagPlan._(size, _evenly(seats, widths, size, width), widths);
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

  /// Between two tags on a row and between two rows, as shares of [size].
  static const _across = 0.5;
  static const _down = 0.4;

  double get gap => size * _across;

  /// How far a row's top is under the last one's.
  double get step => NameTag.heightOf(size) + size * _down;

  /// The height all its tags take.
  double get height =>
      rows.isEmpty ? 0 : (rows.length - 1) * step + NameTag.heightOf(size);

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
  (List<NightSeat>, List<TextStyle>, double, double, double)? _for;
  late TagPlan _plan;

  /// [seats]' tags with names at most [most] tall (the phone's text size not
  /// yet in it), in [width] by [room].
  TagPlan plan(
    BuildContext context,
    List<NightSeat> seats, {
    required double most,
    required double width,
    required double room,
  }) {
    final drawn = MediaQuery.textScalerOf(context).scale(most);
    final styles = NameTag.stylesOf(context.skin);
    final last = _for;
    if (last != null &&
        listEquals(last.$1, seats) &&
        listEquals(last.$2, styles) &&
        last.$3 == drawn &&
        last.$4 == width &&
        last.$5 == room) {
      return _plan;
    }
    // The plan holds the seats themselves, including their emblems.
    _for = (List.of(seats), styles, drawn, width, room);
    return _plan = TagPlan.of(
      context.skin,
      seats,
      most: drawn,
      width: width,
      room: room,
    );
  }
}

/// 08: every player's name on the board, each in one place all through the talk
/// ([TagPlan]): bright with the hourglass while still to go, pressed flat and
/// dim once ready, dark with a phone face down for one whose phone is silent ([NameTag]).
/// Plain when the server did not say who is ready.
class BoardTags extends StatelessWidget {
  const BoardTags({super.key, required this.me, required this.plan});

  final GameMe me;
  final TagPlan plan;

  @override
  Widget build(BuildContext context) => Column(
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
  );
}

/// 04: under the button, a small tag for each player still to look, yours too
/// ([TagsToGo]). The room is the whole table's from the first frame, so the
/// card above never changes size. Where that is more than [most] they scroll
/// and the card keeps its room: they run on to the screen's edge, where half a
/// row says that more follow. The last one comes to rest clear of the edge.
class WaitingTags extends StatelessWidget {
  const WaitingTags(
    this.me, {
    super.key,
    required this.planner,
    required this.most,
    required this.under,
  });

  final GameMe me;

  /// The tallest they may be.
  final double most;

  /// The air under them, to the screen's edge: theirs too.
  final double under;

  /// The screen's, which asks it for [heightOf] too.
  final TagPlanner planner;

  /// Whether there is anything to draw: the server said who is still to go.
  static bool shows(GameMe me) => me.progress?.pending != null;

  /// The most of the page's height the tags take before their names are set
  /// smaller.
  static const _share = 0.2;

  /// [seats]' tags beside a screen's button, [width] wide (04 and 09).
  static TagPlan planOf(
    BuildContext context,
    List<NightSeat> seats,
    TagPlanner planner,
    double width,
  ) => planner.plan(
    context,
    seats,
    most: ReadingFloor.act,
    width: width,
    room: MediaQuery.sizeOf(context).height * _share,
  );

  static double _height(TagPlan plan, double most, double under) {
    if (plan.height <= most) return plan.height;
    final half = NameTag.heightOf(plan.size) / 2;
    final whole = math.min(
      (most + under - half) ~/ plan.step,
      plan.rows.length - 1,
    );
    return math.max(plan.step, whole * plan.step + half - under);
  }

  /// The height they take in [width], whoever is done: the card's reach goes
  /// by it too.
  static double heightOf(
    BuildContext context,
    GameMe me,
    TagPlanner planner,
    double width, {
    required double most,
    required double under,
  }) => _height(planOf(context, me.seats, planner, width), most, under);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final plan = planOf(context, me.seats, planner, box.maxWidth);
      // They have the room at the cog's right; as far as the names leave
      // some, they stand in the middle of the phone, under the button.
      final beside = math.min(
        FootRow.words - FootRow.edge,
        math.max<double>(
          0,
          box.maxWidth - plan.rows.map(plan.rowWidth).fold(0, math.max),
        ),
      );
      final tags = Padding(
        padding: EdgeInsets.only(right: beside),
        child: TagsToGo(me: me, plan: plan, width: box.maxWidth - beside),
      );
      final height = _height(plan, most, under);
      if (height >= plan.height) {
        return Padding(
          padding: EdgeInsets.only(bottom: under),
          child: tags,
        );
      }

      // Only the names scroll. Count nonempty rows as TagsToGo does so
      // the last waiter comes into view even from the end of a long list.
      final rows = plan.rows
          .where(
            (row) => row.any(
              (seat) => Waiting.stateOf(me, seat.id) == TagState.pending,
            ),
          )
          .length;
      return SizedBox(
        height: height + under,
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.only(bottom: under),
          physics: _RowScrollPhysics(plan.step),
          // The list closes up as the rows do: at its end, the names still
          // to go stay where they are as one above them finishes.
          child: TweenAnimationBuilder<double>(
            key: ObjectKey(plan),
            tween: Tween(end: math.max(1, rows) * plan.step),
            duration: Motion.within(context, Motion.settle),
            curve: Motion.curve,
            builder: (context, height, child) =>
                SizedBox(height: height, child: child),
            // A waiting scrap is raised by paint alone. Put its paper
            // inside its own row, clear of the row above.
            child: Padding(
              padding: EdgeInsets.only(
                top: context.dress.isPaper ? -PaperPiece.lift.dy : 0,
              ),
              child: tags,
            ),
          ),
        ),
      );
    },
  );
}

/// Goes as far as the swipe sends it, and comes to rest with a whole row at
/// the top, or at the end of the list with one at the bottom.
class _RowScrollPhysics extends ScrollPhysics {
  const _RowScrollPhysics(this.step, {super.parent});

  final double step;

  @override
  _RowScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _RowScrollPhysics(step, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final free = super.createBallisticSimulation(position, velocity);
    if (position.outOfRange) return free;
    final last = position.maxScrollExtent;
    final end = (free?.x(double.infinity) ?? position.pixels).clamp(0.0, last);
    final row = math.min((end / step).round() * step, last);
    final rests = last - end < (end - row).abs() ? last : row;
    final tolerance = toleranceFor(position);
    if ((rests - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      rests,
      velocity,
      tolerance: tolerance,
    );
  }
}

/// The tags of [plan]'s players who are still to go, [plan]'s height whoever
/// is done. A tag keeps its row, and one who is done fades where they are. As
/// it fades the rest of that row close up, once and slowly, and so do the rows
/// (04); or nothing moves at all ([inPlace]: 09).
class TagsToGo extends StatefulWidget {
  const TagsToGo({
    super.key,
    required this.me,
    required this.plan,
    required this.width,
    this.inPlace = false,
  });

  final GameMe me;
  final TagPlan plan;
  final double width;

  /// Every tag stays where it first lay.
  final bool inPlace;

  @override
  State<TagsToGo> createState() => _TagsToGoState();
}

class _TagsToGoState extends State<TagsToGo> {
  TagPlan? _last;

  /// Where each tag drawn so far is, or was when its player finished.
  var _places = <int, Offset>{};

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final plan = widget.plan;
    // A new phone or text size puts every tag in its place at once.
    final still = !identical(plan, _last);
    _last = plan;
    if (still) _places = {};
    final waiting = _place();
    final fade = Motion.within(context, Motion.settle);
    final seats = plan.rows.expand((row) => row);
    return SizedBox(
      width: widget.width,
      height: plan.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final seat in [
            ...seats.where((seat) => !waiting.contains(seat.id)),
            ...seats.where((seat) => waiting.contains(seat.id)),
          ])
            if (_places[seat.id] case final at?)
              AnimatedPositioned(
                key: ValueKey(seat.id),
                duration: still ? Duration.zero : fade,
                curve: Motion.curve,
                left: at.dx,
                top: at.dy,
                child: _FadingTag(
                  shown: waiting.contains(seat.id),
                  child: NameTag(
                    name: seat.name,
                    token: seat.token,
                    size: plan.size,
                    you: seat.id == me.playerId,
                    state: TagState.pending,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  /// Puts every tag still to go in its place and says whose they are; the
  /// others keep the place they had.
  Set<int> _place() {
    final plan = widget.plan;
    final rows = [
      for (final row in plan.rows)
        [
          for (final seat in row)
            if (widget.inPlace || _toGo(seat)) seat,
        ],
    ]..removeWhere((row) => row.isEmpty);
    for (final (i, row) in rows.indexed) {
      var left = (widget.width - plan.rowWidth(row)) / 2;
      for (final seat in row) {
        _places[seat.id] = Offset(left, i * plan.step);
        left += plan.widths[seat.id]! + plan.gap;
      }
    }
    return {
      for (final seat in rows.expand((row) => row))
        if (_toGo(seat)) seat.id,
    };
  }

  bool _toGo(NightSeat seat) =>
      Waiting.stateOf(widget.me, seat.id) == TagState.pending;
}

/// A tag that fades as its player finishes, and is then not there; one who is
/// to go again before it went comes back from where the fade was. While it
/// fades, a screen reader no longer finds it.
class _FadingTag extends StatelessWidget {
  const _FadingTag({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: shown ? 1 : 0),
    duration: Motion.within(context, Motion.settle),
    curve: Motion.curve,
    builder: (context, share, child) => share == 0
        ? const SizedBox.shrink()
        : Opacity(opacity: share, child: child),
    child: ExcludeSemantics(excluding: !shown, child: child),
  );
}
