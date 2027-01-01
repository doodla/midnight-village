import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/faces/held_face.dart';
import '../../../../design_system/feel/foot_guard.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/feel/press.dart';
import '../../../../design_system/feel/press_paint.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/paper_piece.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/game_me.dart';
import '../../domain/knock.dart';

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
  const TagPlan._(this.size, this.rows, this.widths, this.least);

  factory TagPlan.of(
    Skin skin,
    List<NightSeat> seats, {
    required double most,
    required double width,
    required double room,
    double least = 0,
  }) {
    TagPlan at(double size) {
      final widths = {
        for (final seat in seats)
          seat.id: NameTag.widthOf(skin, seat.name, size: size),
      };
      return TagPlan._(
        size,
        _evenly(seats, widths, size, width),
        widths,
        least,
      );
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

  /// The least [height]: a finger's, where one of the tags can be tapped.
  final double least;

  /// The height all its tags take, in the middle of it where it is [least].
  double get height => math.max(least, _tall);

  double get _tall =>
      rows.isEmpty ? 0 : (rows.length - 1) * step + NameTag.heightOf(size);

  /// Where each tag of [rows] is, the rows in the middle of [width].
  Map<int, Offset> placesOf(List<List<NightSeat>> rows, double width) {
    final top = (height - _tall) / 2;
    final places = <int, Offset>{};
    for (final (i, row) in rows.indexed) {
      var left = (width - rowWidth(row)) / 2;
      for (final seat in row) {
        places[seat.id] = Offset(left, top + i * step);
        left += widths[seat.id]! + gap;
      }
    }
    return places;
  }

  /// How far round a tag at [top] its taps reach: a finger's height, inside
  /// [height].
  EdgeInsets reachOf(double top) {
    final tag = NameTag.heightOf(size);
    if (tag >= Sizes.finger || least == 0) return EdgeInsets.zero;
    final from = (top + tag / 2 - Sizes.finger / 2).clamp(
      0.0,
      height - Sizes.finger,
    );
    return EdgeInsets.only(
      top: math.max(0, top - from),
      bottom: math.max(0, from + Sizes.finger - top - tag),
    );
  }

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
  (List<NightSeat>, List<TextStyle>, double, double, double, double)? _for;
  late TagPlan _plan;

  /// [seats]' tags with names at most [most] tall (the phone's text size not
  /// yet in it), in [width] by [room].
  TagPlan plan(
    BuildContext context,
    List<NightSeat> seats, {
    required double most,
    required double width,
    required double room,
    double least = 0,
  }) {
    final drawn = MediaQuery.textScalerOf(context).scale(most);
    final styles = NameTag.stylesOf(context.skin);
    final last = _for;
    if (last != null &&
        listEquals(last.$1, seats) &&
        listEquals(last.$2, styles) &&
        last.$3 == drawn &&
        last.$4 == width &&
        last.$5 == room &&
        last.$6 == least) {
      return _plan;
    }
    // The plan holds the seats themselves, including their emblems.
    _for = (List.of(seats), styles, drawn, width, room, least);
    return _plan = TagPlan.of(
      context.skin,
      seats,
      most: drawn,
      width: width,
      room: room,
      least: least,
    );
  }
}

/// The [tag] of [seat]: once the table waits for them alone, a tap on it
/// knocks ([Knock.askable]). It goes down under the finger with a light buzz at
/// once, and jumps when the table hears the knock. It looks no different.
class KnockableTag extends StatefulWidget {
  const KnockableTag({
    super.key,
    required this.me,
    required this.seat,
    required this.onKnock,
    this.reach = EdgeInsets.zero,
    required this.tag,
  });

  final GameMe me;
  final int seat;
  final VoidCallback? onKnock;

  /// How far round the tag a tap is on it ([TagPlan.reachOf]).
  final EdgeInsets reach;

  /// The tag, given the way to knock when there is one.
  final NameTag Function(VoidCallback? knock) tag;

  @override
  State<KnockableTag> createState() => _KnockableTagState();
}

class _KnockableTagState extends State<KnockableTag> {
  /// The table waits for them alone, or did until they were done too: a knock
  /// may be on its way as the next stage comes.
  var _last = false;

  @override
  Widget build(BuildContext context) {
    final onKnock = widget.onKnock;
    final knocks = onKnock != null && Knock.askable(widget.me) == widget.seat;
    final pending = widget.me.progress?.pending;
    if (pending == null || pending.isNotEmpty) _last = knocks;
    return TappedLast(
      on: _last,
      child: Pressable(
        enabled: knocks,
        builder: (context, press, child) =>
            PressSettle(press: press, child: child!),
        child: OpenDay(
          child: Builder(
            builder: (context) => GestureDetector(
              behavior: knocks ? HitTestBehavior.opaque : null,
              excludeFromSemantics: true,
              onTap: !knocks
                  ? null
                  : () {
                      Haptics.light(context);
                      onKnock();
                    },
              child: Padding(
                padding: widget.reach,
                child: widget.tag(knocks ? onKnock : null),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 08: every player's name on the board, each in one place all through the talk
/// ([TagPlan]): bright with the hourglass while still to go, pressed flat and
/// dim once ready, torn and dark with "Left" for one who left ([NameTag]).
/// Plain when the server did not say who is ready.
class BoardTags extends StatelessWidget {
  const BoardTags({
    super.key,
    required this.me,
    required this.plan,
    this.knock,
    this.onKnock,
  });

  final GameMe me;
  final TagPlan plan;
  final Knock? knock;
  final VoidCallback? onKnock;

  @override
  Widget build(BuildContext context) {
    final width = plan.rows.map(plan.rowWidth).fold(0.0, math.max);
    final places = plan.placesOf(plan.rows, width);
    final last = Knock.askable(me);
    final seats = plan.rows.expand((row) => row);
    return SizedBox(
      width: width,
      height: plan.height,
      child: Stack(
        children: [
          // Over the others: its taps reach a little past it.
          for (final seat in [
            ...seats.where((seat) => seat.id != last),
            ...seats.where((seat) => seat.id == last),
          ])
            _at(seat, places[seat.id]!),
        ],
      ),
    );
  }

  Widget _at(NightSeat seat, Offset at) {
    final reach = plan.reachOf(at.dy);
    return Positioned(
      key: ValueKey(seat.id),
      left: at.dx,
      top: at.dy - reach.top,
      child: KnockableTag(
        me: me,
        seat: seat.id,
        onKnock: onKnock,
        reach: reach,
        tag: (onKnock) => NameTag(
          name: seat.name,
          token: seat.token,
          size: plan.size,
          you: seat.id == me.playerId,
          state: Waiting.stateOf(me, seat.id),
          knocks: knock.on(seat.id),
          onKnock: onKnock,
        ),
      ),
    );
  }
}

/// 04: under the count, a small tag for each player still to look, yours too
/// ([TagsToGo]). The room is the whole table's from the first frame, so the
/// card above never changes size.
class WaitingTags extends StatelessWidget {
  const WaitingTags(this.me, {super.key, required this.planner});

  final GameMe me;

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
    double width, {
    double most = ReadingFloor.act,
    double least = 0,
  }) => planner.plan(
    context,
    seats,
    most: most,
    width: width,
    room: MediaQuery.sizeOf(context).height * _share,
    least: least,
  );

  // A short, wide browser window may have less height than even the
  // revealed card needs. Keep one whole line under Ready in that case.
  // The card's reach and the tags must agree, including after a resize.
  static double _height(BuildContext context, TagPlan plan) {
    final size = MediaQuery.sizeOf(context);
    if (size.width > size.height &&
        plan.rows.length > 1 &&
        size.height < HeldFace.readable(context)) {
      return plan.step;
    }
    return plan.height;
  }

  /// The height they take in [width], whoever is done.
  static double heightOf(
    BuildContext context,
    GameMe me,
    TagPlanner planner,
    double width,
  ) => _height(context, planOf(context, me.seats, planner, width));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final plan = planOf(context, me.seats, planner, box.maxWidth);
      final tags = TagsToGo(me: me, plan: plan, width: box.maxWidth);
      final height = _height(context, plan);
      if (height == plan.height) return tags;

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
        height: height,
        child: ClipRect(
          child: SingleChildScrollView(
            primary: false,
            // Let a reader ask for any name with showOnScreen. Page
            // physics alone would refuse that request. Keep its snapping
            // for a swipe so a row settles with every name in full.
            physics: const ScrollPhysics(parent: PageScrollPhysics()),
            child: SizedBox(
              height: math.max(1, rows) * plan.step,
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
        ),
      );
    },
  );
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
    this.knock,
    this.onKnock,
  });

  final GameMe me;
  final TagPlan plan;
  final double width;

  /// Every tag stays where it first lay.
  final bool inPlace;
  final Knock? knock;
  final VoidCallback? onKnock;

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
                top: at.dy - plan.reachOf(at.dy).top,
                child: _FadingTag(
                  shown: waiting.contains(seat.id),
                  child: KnockableTag(
                    me: me,
                    seat: seat.id,
                    onKnock: widget.onKnock,
                    reach: plan.reachOf(at.dy),
                    tag: (onKnock) => NameTag(
                      name: seat.name,
                      token: seat.token,
                      size: plan.size,
                      you: seat.id == me.playerId,
                      state: TagState.pending,
                      knocks: widget.knock.on(seat.id),
                      onKnock: onKnock,
                    ),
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
    _places.addAll(plan.placesOf(rows, widget.width));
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
