import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:flutter/widgets.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/art_precache.dart';
import '../../../design_system/primitives/deckled_paper.dart';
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

  /// The widest a house is drawn: a few friends are a street, not a poster.
  static const widest = 108.0;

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
  /// [nameSize], text scale included; [padding] what its slip adds.
  static StreetPlan of({
    required int houses,
    required double room,
    required double widestWord,
    required double nameSize,
    required double padding,
  }) {
    // Rows as even as they can be: up to five in one, then two rows.
    final wanted = houses <= 5 ? houses : (houses / 2).ceil();
    for (var across = wanted; across > 1; across--) {
      final place = room / across;
      final share = (place - padding) / widestWord;
      if (share >= _leastShare || across == 2) {
        // The last hair is left out, so a word never meets its slip's edge.
        final fitted = share >= 1 ? 1.0 : math.max(0, share) * 0.99;
        // A name that needs more than a house keeps its place.
        final least = math.min(place, widestWord * fitted + padding);
        final width = math.max(math.min(place, widest), least);
        final rows = (houses / across).ceil();
        return StreetPlan(
          across: across,
          place: width,
          house: rows >= lowRows ? math.min(width, low) : width,
          nameSize: nameSize * fitted,
        );
      }
    }
    return StreetPlan(
      across: 1,
      place: room,
      house: math.min(room, widest),
      nameSize: nameSize,
    );
  }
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
  /// Sat down since the last frame: dark for that one frame, so the light is
  /// seen to come on.
  final _arriving = <int>{};

  /// Left: their house stands dark for a moment where it was.
  final _leaving = <int, (int, StreetFriend)>{};
  final _timers = <Timer>[];

  /// The house width whose pictures are asked for.
  double? _ready;

  /// Every house, light and sign at [width], ahead of whoever sits down next:
  /// a friend's sign is never fetched at that moment.
  void _makeReady(double width) {
    if (_ready == width) return;
    _ready = width;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        precacheArt(
          FriendHouse.pictures(context.skin, width),
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          bundle: DefaultAssetBundle.of(context),
          paced: true,
          stop: () => !mounted || _ready != width,
        ),
      );
    });
  }

  @override
  void didUpdateWidget(FriendStreet old) {
    super.didUpdateWidget(old);
    final now = {for (final f in widget.friends) f.id};
    final before = {for (final f in old.friends) f.id};
    if (listEquals([...now], [...before])) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _leaving.removeWhere((id, _) => now.contains(id));
    _arriving.addAll(now.difference(before));
    if (_arriving.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(_arriving.clear);
      });
    }
    for (final (at, friend) in old.friends.indexed) {
      if (now.contains(friend.id)) continue;
      _leaving[friend.id] = (at, friend);
      _timers.add(
        Timer(Motion.settle, () {
          if (mounted) setState(() => _leaving.remove(friend.id));
        }),
      );
    }
  }

  @override
  void dispose() {
    for (final timer in _timers) {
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
        );
        _makeReady(plan.house);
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
    return friend.away ? HouseLight.dimmed : HouseLight.lit;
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

  /// The ground's strip, and how far the slips hang into it.
  static const _ground = 14.0;

  @override
  Widget build(BuildContext context) {
    var tallest = 0.0;
    for (var k = 0; k < places.length; k++) {
      tallest = math.max(tallest, FriendHouse.heightFor(plan.house, _shape(k)));
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Reaches past the screen's margins: the street goes on.
        Positioned(
          left: -Space.xl,
          right: -Space.xl,
          top: tallest - Space.xxs,
          height: _ground,
          child: DecoratedBox(
            decoration: deckledPaper(
              context,
              fill: context.skin.night.panel,
              id: (#street, index),
            ),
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
                ),
              ),
          ],
        ),
      ],
    );
  }

  int _shape(int k) => (index + k) % FriendHouse.shapes;
}

class _Place extends StatelessWidget {
  const _Place({
    required this.friend,
    required this.light,
    required this.shape,
    required this.plan,
    required this.street,
  });

  final StreetFriend? friend;
  final HouseLight light;
  final int shape;
  final StreetPlan plan;

  /// How tall the row's tallest house is: every foot stands there.
  final double street;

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
          const SizedBox(height: Space.xxs),
          if (friend != null)
            AnimatedOpacity(
              duration: Motion.within(context, Motion.quick),
              // A sixth of the way to switched off: away, and still read.
              opacity: switch (light) {
                HouseLight.lit => 1,
                HouseLight.dimmed => 1 - (1 - skin.dimmed) / 6,
                HouseLight.out => 0,
              },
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
                        ],
                      ),
                    ),
                  ),
                  if (friend.own) YouTag(ink: ink),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
