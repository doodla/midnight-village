import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/widgets.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/art_precache.dart';
import '../../../design_system/primitives/fit_line.dart';
import '../../../design_system/primitives/paper_piece.dart';
import '../../../design_system/primitives/you_tag.dart';
import '../../../design_system/skin/art_set.dart';
import '../../../design_system/skin/dress_style.dart';
import '../../../design_system/skin/skin.dart';
import '../../../design_system/village/friend_house.dart';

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
}

/// How a street stands in the room it has: how many houses to a row, how wide
/// each is, the size every name is set at. Pure, so it is tested alone.
@immutable
class StreetPlan {
  const StreetPlan({
    required this.across,
    required this.place,
    required this.house,
    required this.nameSize,
    required this.slip,
    this.twoHeights = false,
    this.inwards = 0,
  });

  /// Houses side by side in a full row.
  final int across;

  /// The width each friend has, their name's room.
  final double place;

  /// A house's width: its place's, so they stand wall to wall, unless long
  /// names need rows enough to push the cards away ([lowRows]).
  final double house;

  /// The size names are set at, before the phone's own text scale.
  final double nameSize;

  /// The widest a name's slip may be.
  final double slip;

  /// Long names: every other slip hangs lower, so each may reach under its
  /// neighbours' houses and the houses stay side by side.
  final bool twoHeights;

  /// How far the slips at a row's two ends hang towards its middle, so they
  /// stay on the screen.
  final double inwards;

  /// From this many rows the houses are at most [low] wide.
  static const lowRows = 3;
  static const low = 72.0;

  /// The least a name shrinks to for one more house in the row.
  static const _leastShare = 0.875;

  /// Where each row of [houses] starts and ends, as even as they can be, so no
  /// house is left alone at the end.
  List<(int, int)> rowsOf(int houses) {
    final rows = (houses / across).ceil();
    final ends = [
      for (var row = 0; row <= rows; row++) (houses * row / rows).ceil(),
    ];
    return [for (var row = 0; row < rows; row++) (ends[row], ends[row + 1])];
  }

  /// Plans [houses] in [room]. [widestWord] is the widest word of any name at
  /// [nameSize], text scale included; [padding] what its slip adds; [margin]
  /// how far past the room a slip at a row's end may reach.
  static StreetPlan of({
    required int houses,
    required double room,
    required double widestWord,
    required double nameSize,
    required double padding,
    double margin = 0,
  }) {
    // Rows as even as they can be: up to five in one, then two rows.
    final wanted = houses <= 5 ? houses : (houses / 2).ceil();
    for (var across = wanted; across > 1; across--) {
      final place = math.min(room / across, FriendHouse.widest);
      // How far the row's ends stand from the room's: a slip may use it.
      final ends = (room - place * across) / 2 + margin;
      for (final twoHeights in [false, true]) {
        final slip = twoHeights
            ? _slipAt(across, place, ends)
            : math.min(room / across, place + 2 * ends);
        final share = (slip - padding) / widestWord;
        if (share < _leastShare && !(across == 2 && twoHeights)) continue;
        // The last hair is left out, so a word never meets its slip's edge.
        final fitted = share >= 1 ? 1.0 : math.max(0, share) * 0.99;
        // A name that needs more than a house keeps its place.
        final width = twoHeights
            ? place
            : math.max(place, math.min(slip, widestWord * fitted + padding));
        final rows = (houses / across).ceil();
        return StreetPlan(
          across: across,
          place: width,
          house: rows >= lowRows ? math.min(place, low) : place,
          nameSize: nameSize * fitted,
          slip: twoHeights ? slip : width,
          twoHeights: twoHeights,
          inwards: twoHeights ? math.max(0, (slip - place) / 2 - ends) : 0,
        );
      }
    }
    return StreetPlan(
      across: 1,
      place: room,
      house: math.min(room, FriendHouse.widest),
      nameSize: nameSize,
      slip: room,
    );
  }
}

/// The widest slip when every other one hangs lower: slips at one height are
/// two places apart, less what the row's ends give up to stay in [ends].
double _slipAt(int across, double place, double ends) =>
    math.min(2 * place - Space.xs, switch (across) {
      2 => place + 2 * ends,
      // Both slips at one height are the row's ends.
      3 => (3 * place + 2 * ends - Space.xs) / 2,
      _ => (5 * place + 2 * ends - 2 * Space.xs) / 3,
    });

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
  /// Sat down since the last frame: dark for that one frame, so the light is
  /// seen to come on.
  final _arriving = <int>{};

  /// Left: their house stands dark for a moment where it was.
  final _leaving = <int, (int, StreetFriend)>{};
  final _gone = <int, Timer>{};

  /// Sat down while this was up, their phone not heard yet: a join comes
  /// before its phone's line. They are here all the same, for [_heardWithin].
  final _new = <int, Timer>{};
  static const _heardWithin = Duration(seconds: 5);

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
        _after(_new, f.id, _heardWithin, () {});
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
    if (_arriving.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_arriving.clear);
      });
    }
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
        );
        final rows = Column(
          spacing: Space.xs,
          children: [
            for (final (from, to) in plan.rowsOf(places.length))
              _StreetRow(
                index: from,
                places: places.sublist(from, to),
                plan: plan,
                lightOf: _lightOf,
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
    if (friend == null ||
        _arriving.contains(friend.id) ||
        _leaving.containsKey(friend.id)) {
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
  });

  /// The row's first place in the street.
  final int index;
  final List<StreetFriend?> places;
  final StreetPlan plan;
  final HouseLight Function(StreetFriend? friend) lightOf;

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
                key: ValueKey(friend?.id ?? -1 - index - k),
                width: plan.place,
                child: _Place(
                  friend: friend,
                  light: lightOf(friend),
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
          ],
        ),
      ],
    );
  }

  int _shape(int k) => FriendHouse.shapeOf(index + k);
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

class _Place extends StatelessWidget {
  const _Place({
    required this.friend,
    required this.light,
    required this.shape,
    required this.plan,
    required this.street,
    required this.drop,
    required this.shift,
  });

  final StreetFriend? friend;
  final HouseLight light;
  final int shape;
  final StreetPlan plan;

  /// How tall the row's tallest house is: every foot stands there.
  final double street;

  /// How much lower the name hangs ([StreetPlan.twoHeights]).
  final double drop;

  /// How far the name hangs to the right ([StreetPlan.inwards]).
  final double shift;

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

    return tall(friend.name, type.name.copyWith(fontSize: plan.nameSize)) +
        (friend.practice ? tall(TableCopy.practice, type.tag) : 0) +
        slipPad.vertical +
        Space.xxs;
  }

  static const slipPad = EdgeInsets.symmetric(
    horizontal: Space.xs,
    vertical: Space.xxs,
  );

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final friend = this.friend;
    final ink = PaperPiece.inkOf(context, PaperPart.tag);
    return MergeSemantics(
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
                ),
              ),
            ),
          ),
          SizedBox(height: Space.xxs + drop),
          if (friend != null)
            AnimatedOpacity(
              duration: Motion.within(context, Motion.quick),
              // A sixth of the way to switched off: away, and still read.
              opacity: switch (light) {
                HouseLight.lit => 1,
                HouseLight.dimmed => 1 - (1 - skin.dimmed) / 6,
                HouseLight.out => 0,
              },
              child: Transform.translate(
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
                          padding: slipPad,
                          child: Column(
                            children: [
                              FitWords(
                                friend.name,
                                textAlign: TextAlign.center,
                                style: skin.typography.name.copyWith(
                                  color: ink,
                                  fontSize: plan.nameSize,
                                ),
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
              ),
            ),
        ],
      ),
    );
  }
}
