import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/widgets.dart';

import '../../../core/healing/healing.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/step_clock.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/art_precache.dart';
import '../../../design_system/primitives/fit_line.dart';
import '../../../design_system/primitives/paper_piece.dart';
import '../../../design_system/primitives/twine.dart';
import '../../../design_system/primitives/you_tag.dart';
import '../../../design_system/skin/art_set.dart';
import '../../../design_system/skin/dress_style.dart';
import '../../../design_system/skin/skin.dart';
import '../../../design_system/village/friend_house.dart';
import 'street_plan.dart';

/// A friend at the table, as the street shows them.
@immutable
class StreetFriend {
  const StreetFriend({
    required this.id,
    required this.name,
    required this.token,
    this.own = false,
    this.practice = false,
    this.away = false,
  });

  final int id;
  final String name;
  final TokenId? token;
  final bool own;
  final bool practice;

  /// Their phone dropped: the light burns low, sign and name stay.
  final bool away;

  /// Whether [other] looks the same on the street, their light aside.
  bool looksLike(StreetFriend other) =>
      id == other.id &&
      name == other.name &&
      token == other.token &&
      own == other.own &&
      practice == other.practice;
}

/// Everyone at the table as a street: a house each, wall to wall, their window
/// lit with their sign in it and their name on a slip at its foot. A dark house
/// is a seat waited for: up to [seats], or to the fewest a game takes. When
/// someone sits down their light comes on; when they leave it goes out and the
/// house goes. Names wrap between words or are set smaller together, never cut.
class FriendStreet extends StatefulWidget {
  const FriendStreet({
    super.key,
    required this.friends,
    required this.fewest,
    this.seats,
  });

  final List<StreetFriend> friends;

  /// The fewest a game takes: the street is never shorter.
  final int fewest;

  /// The number the table is set for, if any.
  final int? seats;

  @override
  State<FriendStreet> createState() => _FriendStreetState();
}

class _FriendStreetState extends State<FriendStreet> {
  /// Sat down since the last frame ([_Place.arrives]).
  final _arriving = <int>{};

  /// Each place as last built, by its key: one that has not changed is handed
  /// back as it was, so a friend who sits down builds no other house again.
  final _places = <int, _Place>{};

  _Place _keep(int key, _Place place) {
    final last = _places[key];
    if (last != null && last.sameAs(place)) return last;
    return _places[key] = place;
  }

  /// Left: their house stands dark for a moment where it was.
  final _leaving = <int, (int, StreetFriend)>{};
  final _gone = <int, Timer>{};

  /// Sat down while this was up, their phone not heard yet: a join comes
  /// before its phone's line. They are here all the same, for
  /// [HealTiming.heardAfterJoin].
  final _new = <int, Timer>{};

  /// Every house, light and sign, ahead of whoever sits down next: a friend's
  /// sign is never fetched or decoded at that moment.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        precacheArt(
          FriendHouse.pictures(context.skin),
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          bundle: DefaultAssetBundle.of(context),
          paced: true,
          stop: () => !mounted,
        ),
      );
    });
  }

  /// [id]'s own timer in [timers]: a friend who comes or goes again starts a
  /// new one, never ended by the old.
  void _after(Map<int, Timer> timers, int id, Duration time, VoidCallback end) {
    timers.remove(id)?.cancel();
    timers[id] = Timer(time, () {
      timers.remove(id);
      setState(end);
    });
  }

  @override
  void didUpdateWidget(FriendStreet old) {
    super.didUpdateWidget(old);
    final now = {for (final f in widget.friends) f.id};
    final before = {for (final f in old.friends) f.id};
    for (final f in widget.friends) {
      if (!f.away) {
        _new.remove(f.id)?.cancel();
      } else if (!before.contains(f.id)) {
        _after(_new, f.id, HealTiming.heardAfterJoin, () {});
      }
    }
    if (listEquals([...now], [...before])) return;
    final arrived = now.difference(before);
    for (final id in before.difference(now)) {
      _new.remove(id)?.cancel();
    }
    if (MediaQuery.disableAnimationsOf(context)) return;
    for (final id in arrived) {
      _leaving.remove(id);
      _gone.remove(id)?.cancel();
    }
    _arriving.addAll(arrived);
    // Once lit, a place that moves to another row does not arrive again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _arriving.forEach(_places.remove);
      _arriving.clear();
    });
    for (final (at, friend) in old.friends.indexed) {
      if (now.contains(friend.id)) continue;
      _leaving[friend.id] = (at, friend);
      _after(_gone, friend.id, Motion.settle, () {
        _leaving.remove(friend.id);
      });
    }
  }

  @override
  void dispose() {
    for (final timer in [..._new.values, ..._gone.values]) {
      timer.cancel();
    }
    super.dispose();
  }

  double _widestWord(BuildContext context, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 1.0;
    for (final word in widget.friends.expand((f) => f.name.split(' '))) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textScaler: scaler,
        maxLines: 1,
        textDirection: Directionality.of(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }

  @override
  Widget build(BuildContext context) {
    final style = context.skin.typography.name;
    // Who is here, then the seats waited for (null); one who just left holds
    // their place a moment longer.
    final places = <StreetFriend?>[...widget.friends];
    for (final (at, friend) in _leaving.values) {
      places.insert(math.min(at, places.length), friend);
    }
    final least = math.max(widget.fewest, widget.seats ?? 0);
    while (places.length < least) {
      places.add(null);
    }
    final widestWord = _widestWord(context, style);
    return LayoutBuilder(
      builder: (context, room) {
        final plan = StreetPlan.of(
          houses: places.length,
          room: room.maxWidth,
          widestWord: widestWord,
          nameSize: style.fontSize!,
          padding: _Place.slipPad.horizontal + Space.xxs,
          margin: Space.gutter - Space.xxs,
          short: MediaQuery.heightOf(context) < Sizes.shortScreen,
        );
        _places.removeWhere(
          (key, _) => key >= 0 && !places.any((f) => f?.id == key),
        );
        final rows = Column(
          // A lower name is nearer to its own house than to the next row's.
          spacing: plan.twoHeights ? Space.md : Space.xs,
          children: [
            for (final (from, to) in plan.rowsOf(places.length))
              _StreetRow(
                index: from,
                places: places.sublist(from, to),
                plan: plan,
                lightOf: _lightOf,
                arrives: _arriving.contains,
                keep: _keep,
              ),
          ],
        );
        // The dark houses, said: "5 of 8".
        return switch (widget.seats) {
          final seats? => Semantics(
            container: true,
            explicitChildNodes: true,
            label: TableCopy.seated.fill({
              'd': widget.friends.length,
              'n': seats,
            }),
            child: rows,
          ),
          null => rows,
        };
      },
    );
  }

  HouseLight _lightOf(StreetFriend? friend) {
    if (friend == null || _leaving.containsKey(friend.id)) {
      return HouseLight.out;
    }
    return friend.away && !_new.containsKey(friend.id)
        ? HouseLight.dimmed
        : HouseLight.lit;
  }
}

/// One row: the houses' feet on one line of ground, each name under its house.
class _StreetRow extends StatelessWidget {
  const _StreetRow({
    required this.index,
    required this.places,
    required this.plan,
    required this.lightOf,
    required this.arrives,
    required this.keep,
  });

  /// The row's first place in the street.
  final int index;
  final List<StreetFriend?> places;
  final StreetPlan plan;
  final HouseLight Function(StreetFriend? friend) lightOf;
  final bool Function(int? id) arrives;
  final _Place Function(int key, _Place place) keep;

  @override
  Widget build(BuildContext context) {
    var tallest = 0.0;
    for (var k = 0; k < places.length; k++) {
      tallest = math.max(tallest, FriendHouse.heightFor(plan.house, _shape(k)));
    }
    // This phone's own slip, with its "You", is one of the lower ones.
    final own = places.indexWhere((f) => f?.own ?? false);
    bool low(int k) => plan.twoHeights && (own < 0 ? k : k - own + 1).isOdd;
    var drop = 0.0;
    for (final (k, friend) in places.indexed) {
      if (!plan.twoHeights || low(k) || friend == null) continue;
      drop = math.max(drop, _Place.slipHeight(context, friend, plan));
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Reaches past the screen's margins: the street goes on.
        Positioned(
          left: -Space.gutter,
          right: -Space.gutter,
          top: tallest - Space.xxs,
          bottom: 0,
          child: CustomPaint(
            painter: _GroundPaint(context.skin.night.panel, seed: index),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (k, friend) in places.indexed)
              SizedBox(
                key: ValueKey(_keyOf(k)),
                width: plan.place,
                child: keep(
                  _keyOf(k),
                  _Place(
                    friend: friend,
                    light: lightOf(friend),
                    arrives: arrives(friend?.id),
                    shape: _shape(k),
                    plan: plan,
                    street: tallest,
                    drop: low(k) ? drop : 0,
                    shift: places.length == 1
                        ? 0
                        : k == 0
                        ? plan.inwards
                        : k == places.length - 1
                        ? -plan.inwards
                        : 0,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  int _shape(int k) => FriendHouse.shapeOf(index + k);

  /// A friend's place is theirs; one waited for is its spot in the street.
  int _keyOf(int k) => places[k]?.id ?? -1 - index - k;
}

/// The ground the houses stand on: torn along its top, and gone into the
/// village under the names.
class _GroundPaint extends CustomPainter {
  const _GroundPaint(this.color, {required this.seed});

  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final torn = math.Random(seed);
    final edge = Path()..moveTo(0, size.height);
    for (var x = 0.0; x < size.width; x += 9 + torn.nextDouble() * 9) {
      edge.lineTo(x, torn.nextDouble() * Space.xxs);
    }
    edge
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_GroundPaint old) =>
      color != old.color || seed != old.seed;
}

class _Place extends StatefulWidget {
  const _Place({
    required this.friend,
    required this.light,
    required this.arrives,
    required this.shape,
    required this.plan,
    required this.street,
    required this.drop,
    required this.shift,
  });

  final StreetFriend? friend;
  final HouseLight light;

  /// They sat down just now: the light and the name are seen to come on. Read
  /// once, as the place is built.
  final bool arrives;
  final int shape;
  final StreetPlan plan;

  /// How tall the row's tallest house is: every foot stands there.
  final double street;

  /// How much lower the name hangs ([StreetPlan.twoHeights]).
  final double drop;

  /// How far the name hangs to the right ([StreetPlan.inwards]).
  final double shift;

  /// The names' role at the one size every name of the street has.
  static TextStyle nameStyle(BuildContext context, StreetPlan plan) =>
      context.skin.typography.name.copyWith(fontSize: plan.nameSize);

  /// How tall [friend]'s slip is in [plan], the gap under it included.
  static double slipHeight(
    BuildContext context,
    StreetFriend friend,
    StreetPlan plan,
  ) {
    final type = context.skin.typography;
    double tall(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout(maxWidth: plan.slip - slipPad.horizontal);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    return tall(friend.name, nameStyle(context, plan)) +
        (friend.practice ? tall(TableCopy.practice, type.tag) : 0) +
        slipPad.vertical +
        Space.xxs;
  }

  static const slipPad = EdgeInsets.symmetric(
    horizontal: Space.xs,
    vertical: Space.xxs,
  );

  /// Whether [other] would look exactly as this does.
  bool sameAs(_Place other) =>
      (friend == null
          ? other.friend == null
          : other.friend != null && friend!.looksLike(other.friend!)) &&
      light == other.light &&
      shape == other.shape &&
      plan == other.plan &&
      street == other.street &&
      drop == other.drop &&
      shift == other.shift;

  @override
  State<_Place> createState() => _PlaceState();
}

class _PlaceState extends State<_Place> {
  /// How much of the name shows. The light and the name come on by paint
  /// alone: a rebuild in here would lay the whole page out again.
  final _shown = StepClock();
  bool _placed = false;

  /// A sixth of the way to switched off when away: still read.
  double get _share => switch (widget.light) {
    HouseLight.lit => 1,
    HouseLight.dimmed => 1 - (1 - context.skin.dimmed) / 6,
    HouseLight.out => 0,
  };

  void _show() => _shown.moveTo(
    _share,
    over: Motion.within(context, Motion.quick),
    curve: Motion.curve,
  );

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  /// The name's slip, kept while only the light changes.
  Widget? _slip;

  @override
  void didUpdateWidget(_Place old) {
    super.didUpdateWidget(old);
    _slip = null;
    if (old.light != widget.light) _show();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _slip = null;
    if (_placed) return;
    _placed = true;
    widget.arrives ? _show() : _shown.value = _share;
  }

  Widget _slipOf(StreetFriend friend) {
    final _Place(:plan, :shift) = widget;
    final ink = PaperPiece.inkOf(context, PaperPart.tag);
    return Transform.translate(
      offset: Offset(shift, 0),
      child: OverflowBox(
        fit: OverflowBoxFit.deferToChild,
        maxWidth: math.max(plan.slip, plan.place),
        alignment: Alignment.topCenter,
        child: Column(
          children: [
            PaperPiece(
              part: PaperPart.tag,
              id: friend.name,
              child: Padding(
                padding: _Place.slipPad,
                child: Column(
                  children: [
                    FitWords(
                      friend.name,
                      textAlign: TextAlign.center,
                      style: _Place.nameStyle(
                        context,
                        plan,
                      ).copyWith(color: ink),
                    ),
                    if (friend.practice) PracticeTag(ink: ink),
                    // On the slip: navy on the night has no edge.
                    if (friend.own) YouTag(ink: ink),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  TwineRoute get _thread {
    final _Place(:plan, :shift, :drop) = widget;
    final from = Offset(plan.place / 2, -Space.xxs);
    final to = Offset(plan.place / 2 + shift, Space.sm + drop);
    return TwineRoute.straight(from, to);
  }

  @override
  Widget build(BuildContext context) {
    final _Place(:friend, :light, :shape, :plan, :street, :drop) = widget;
    return MergeSemantics(
      // A light or a name that comes or goes draws its own place again, never
      // the page.
      child: RepaintBoundary(
        child: Column(
          children: [
            SizedBox(
              height: street,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ExcludeSemantics(
                  child: FriendHouse(
                    width: plan.house,
                    light: light,
                    // Goes with the light when a friend leaves.
                    sign: light == HouseLight.out ? null : friend?.token,
                    shape: shape,
                    arrives: widget.arrives,
                  ),
                ),
              ),
            ),
            SizedBox(
              height: Space.xxs + drop,
              width: plan.place,
              // A lower name hangs from its own door.
              child: drop == 0 || friend == null || light == HouseLight.out
                  ? null
                  : Twine(route: _thread),
            ),
            if (friend != null)
              FadeTransition(
                opacity: _shown.view,
                child: _slip ??= _slipOf(friend),
              ),
          ],
        ),
      ),
    );
  }
}
