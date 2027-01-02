part of 'sky_stage.dart';

/// The friends' street on the hill behind the roofs, on the stage of the
/// nightfall, the dawn and the evening: one house a friend, in seat order. At
/// the nightfall their windows go dark one after another; at the dawn and in
/// the evening they light again. A friend whose phone has dropped has an
/// ember, one not there a dark window: what the table's own lists say, the
/// same on every phone.
///
/// Three layers: the houses, dark, and in front of their windows the hill
/// and the roofs, are drawn once (the houses again only while they go out);
/// between them only the lights repaint, and only while one of them changes.
///
/// Who is home is read once a change: news of a friend that lands while the
/// street is on screen waits for the next one, so no window jumps. Houses that
/// go out ([homesGo]) and have begun to go on out, whatever the change becomes.
class _FarStreet extends StatefulWidget {
  const _FarStreet({
    required this.clock,
    required this.turn,
    required this.homes,
    required this.homesGo,
    required this.place,
  });

  final Animation<double> clock;
  final SkyTurn turn;
  final List<HouseLight> homes;
  final bool homesGo;

  /// From the stage's points to the screen's.
  final Rect Function(Rect) place;

  /// A house's wall, and as many of them as the hill holds.
  static const _wall = 31.0;
  static const _most = 10;

  /// The hill and the roofs on the stage (`tool/village_art.py`).
  static const _hillAt = Rect.fromLTWH(0, 425, 390, 120);
  static const _roofsAt = Rect.fromLTWH(0, 438, 390, 406);

  /// The hill's line at [x], and how deep each seat's house sits in it: deeper
  /// than its torn edge dips, so no sky shows under a wall.
  static double _hill(double x) =>
      441 - 7 * math.cos((x - 215) / 390 * 3.1) + (x - 195) * 0.02;
  static const _sunk = [3.0, 2.5, 4.0, 2.5, 3.5, 2.5, 3.0, 4.0, 2.5, 3.0];

  /// From one house to the next: a gap, for each friend's own house, as wide
  /// as the hill has room for; and how far each stands aside of its place.
  static double _step(int count) => math.min(_wall + 7, 360 / count);
  static const _aside = [0.0, 1.5, -1.0, 1.0, -1.5, 0.0, 1.5, -1.0, 1.0, 0.0];

  /// Every picture of the street and the box it is decoded at.
  static List<(ArtImage, Size)> art(Skin skin) => [
    for (final piece in HousePiece.values)
      (skin.art.house(piece), FriendHouse.boxOf(piece, _wall)),
    (skin.art.far(FarPiece.hill), _hillAt.size),
    (skin.art.far(FarPiece.roofs), _roofsAt.size),
  ];

  @override
  State<_FarStreet> createState() => _FarStreetState();
}

class _FarStreetState extends State<_FarStreet> {
  late var _homes = widget.homes;
  late var _homesGo = widget.homesGo;

  @override
  void didUpdateWidget(_FarStreet old) {
    super.didUpdateWidget(old);
    if (widget.clock != old.clock) {
      _homes = widget.homes;
      _homesGo = widget.homesGo;
    } else if (!widget.homesGo) {
      _homesGo = _homesGo && widget.clock.value > Motion.housesGo.begin;
    }
  }

  HousePiece _light(int seat) => _homes[seat] == HouseLight.dimmed
      ? HousePiece.ember
      : HousePiece.lights[seat % HousePiece.lights.length];

  /// How much of the street, its houses and their lights, is there at [t]: in
  /// the evening it goes as the table's own houses stand up, so there are
  /// never two villages.
  double _there(double t) => switch (widget.turn) {
    SkyTurn.evening => 1 - Motion.homesGo.transform(t.clamp(0.0, 1.0)),
    _ => _homesGo ? 1 - Motion.housesGo.transform(t) : 1,
  };

  /// How much of [seat]'s light shows at [t], in a house that is there.
  double _shown(int seat, double t) {
    final (all, length) = switch (widget.turn) {
      SkyTurn.dawn => (Motion.windowsLight, Motion.dawn),
      SkyTurn.evening => (Motion.windowsHome, Motion.playAgain),
      _ => (Motion.windowsDark, Motion.nightfall),
    };
    final from =
        all.begin +
        (all.end - all.begin) *
            seat /
            math.min(_homes.length, _FarStreet._most);
    final turns = widget.turn == SkyTurn.evening
        ? Motion.windowComesHome
        : Motion.windowTurns;
    final turning = turns.inMilliseconds / length.inMilliseconds;
    final passed = ((t - from) / turning).clamp(0.0, 1.0);
    return widget.turn == SkyTurn.nightfall ? 1 - passed : passed;
  }

  @override
  Widget build(BuildContext context) {
    final art = context.skin.art;
    final count = math.min(_homes.length, _FarStreet._most);
    Widget piece(ArtImage image, Rect at, {Animation<double>? opacity}) =>
        Positioned.fromRect(
          rect: widget.place(at),
          child: ArtPicture(image, decodeAt: at.size, opacity: opacity),
        );
    Rect box(int seat, HousePiece piece) {
      final middle =
          _FarStreet._hillAt.width / 2 +
          (seat - (count - 1) / 2) * _FarStreet._step(count) +
          _FarStreet._aside[seat];
      final size = FriendHouse.boxOf(piece, _FarStreet._wall);
      final foot =
          _FarStreet._hill(middle) +
          _FarStreet._sunk[seat] -
          FriendHouse.footOf(piece, _FarStreet._wall);
      return Rect.fromLTWH(
        middle - size.width / 2,
        foot - size.height,
        size.width,
        size.height,
      );
    }

    // Gone, they are not drawn at all, rather than seen through.
    final goes = _homesGo || widget.turn == SkyTurn.evening;
    final here = Watched(widget.clock, (t) => _there(t) > 0 ? 1.0 : 0.0);
    Widget layer(Widget pieces) =>
        Positioned.fill(child: RepaintBoundary(child: pieces));
    Widget street(Widget pieces) =>
        layer(goes ? FadeTransition(opacity: here, child: pieces) : pieces);
    // Cut to the stage inside a picture drawn once: no clip in any frame.
    Widget still(List<Widget> pieces) =>
        ClipRect(child: Stack(children: pieces));
    return Stack(
      children: [
        street(
          still([
            for (var seat = 0; seat < count; seat++)
              piece(
                art.house(HousePiece.houses[FriendHouse.shapeOf(seat)]),
                box(seat, HousePiece.houses[FriendHouse.shapeOf(seat)]),
                opacity: goes ? Watched(widget.clock, _there) : null,
              ),
          ]),
        ),
        street(
          Stack(
            children: [
              for (var seat = 0; seat < count; seat++)
                if (_homes[seat] != HouseLight.out)
                  piece(
                    art.house(_light(seat)),
                    box(seat, _light(seat)),
                    opacity: Watched(
                      widget.clock,
                      (t) => _shown(seat, t) * _there(t),
                    ),
                  ),
            ],
          ),
        ),
        layer(
          still([
            piece(art.far(FarPiece.hill), _FarStreet._hillAt),
            piece(art.far(FarPiece.roofs), _FarStreet._roofsAt),
          ]),
        ),
      ],
    );
  }
}
