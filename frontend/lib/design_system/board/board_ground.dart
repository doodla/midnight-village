import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_hour.dart';
import 'board_places.dart';
import 'board_pictures.dart';
import 'frame_shown.dart';

/// The painted board in the light of one hour, or on its way to the next:
/// [coming] drawn over [now] as strongly as [change] says (0 to 1), with
/// [between] (the moon) behind the roofs. Everything there is to the light is
/// here, so another way of changing it is another one of these.
///
/// Each picture fades by its own paint, not as a layer: no off-screen surface.
class BoardLight extends StatelessWidget {
  const BoardLight({
    super.key,
    required this.places,
    required this.now,
    required this.coming,
    required this.change,
    required this.between,
  });

  final BoardPlaces places;
  final LightPictures now;
  final LightPictures? coming;
  final Animation<double> change;
  final Widget between;

  @override
  Widget build(BuildContext context) {
    final roofs =
        places.shape.roofs * places.size.height / places.shape.size.height;
    Widget picture(
      ui.Image? image,
      double height,
      Animation<double>? opacity,
    ) => Positioned(
      left: 0,
      top: 0,
      width: places.size.width,
      height: height,
      child: RepaintBoundary(
        child: RawImage(
          image: image,
          fit: BoxFit.fill,
          opacity: opacity,
          filterQuality: FilterQuality.medium,
        ),
      ),
    );
    return Stack(
      children: [
        picture(now.plate, places.size.height, null),
        if (coming case final coming?)
          picture(coming.plate, places.size.height, change),
        between,
        // Without its plate there is no village for the roofs to stand on.
        if (now.plate != null) picture(now.roofs, roofs, null),
        if (coming case final coming?) picture(coming.roofs, roofs, change),
      ],
    );
  }
}

/// What everything on the board stands on: the sky, the moon, the roofs, the
/// painted cloth and the lantern on it. One widget that stays, whatever the
/// hour.
///
/// A new [hour] comes in three movements, one after the other: the moon goes
/// to its place, the light changes, the lantern swings once and hangs still.
/// Then nothing here runs. With reduced motion it is one step. An hour not
/// painted yet ([BoardHour.painted]) changes nothing.
///
/// A picture that is lost is asked for again until it comes ([PictureReader]):
/// the board comes up without it, and an hour waits for its own.
class BoardGround extends StatefulWidget {
  const BoardGround({
    super.key,
    required this.places,
    required this.hour,
    this.lampOut = false,
    this.onReady,
    this.onStill,
  });

  final BoardPlaces places;
  final BoardHour hour;

  /// The lantern does not burn: no warm light on the cloth, at any hour.
  final bool lampOut;

  /// Told once, when the first hour's pictures are unpacked, but for the lost.
  final VoidCallback? onReady;

  /// Told each time an hour has come, everything stands still and the next
  /// hour's pictures, if it has any, are in or did not come at once.
  final ValueChanged<BoardHour>? onStill;

  static const moonGoes = Duration(milliseconds: 900);
  static const lightTurns = Duration(milliseconds: 700);
  static const lanternSwings = Motion.swing;
  static const lampTurns = Motion.settle;

  @override
  State<BoardGround> createState() => _BoardGroundState();
}

class _BoardGroundState extends State<BoardGround>
    with TickerProviderStateMixin {
  late final _moon = AnimationController(
    vsync: this,
    duration: BoardGround.moonGoes,
    value: 1,
  );
  late final _light = AnimationController(
    vsync: this,
    duration: BoardGround.lightTurns,
    value: 1,
  );
  late final _swing = AnimationController(
    vsync: this,
    duration: BoardGround.lanternSwings,
    value: 1,
  );

  /// How far the lantern burns: 1 lit, 0 out.
  late final _burn = AnimationController(
    vsync: this,
    duration: BoardGround.lampTurns,
    value: widget.lampOut ? 0 : 1,
  );

  /// The coming light's strength: never nothing, so it is taken in before.
  late final _change = _light.drive(
    Tween(
      begin: TakenIn.unseen,
      end: 1.0,
    ).chain(CurveTween(curve: Curves.easeInOutSine)),
  );

  final _reader = PictureReader();

  /// The light of [_from].
  LightPictures? _now;

  /// The next light, drawn unseen from the moment it is in.
  LightPictures? _coming;
  Future<LightPictures>? _reading;

  /// Their first try, whatever it brought: [_readFor]'s last.
  Future<List<PictureRead>>? _tried;
  BoardHour? _readingHour;
  ui.Image? _moonPicture;
  ui.Image? _lantern;
  ui.Image? _glow;

  late BoardHour _shown = widget.hour.painted ? widget.hour : BoardHour.dusk;
  late BoardHour _from = _shown;

  /// Which change is the latest: an older one that comes back from reading or
  /// moving stops there.
  var _turn = 0;

  /// The turn in which the pictures of another shape are being read: an hour
  /// that comes meanwhile waits for them, or it would come in the old shape's.
  var _beginning = 0;
  BoardShape? _made;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(BoardGround old) {
    super.didUpdateWidget(old);
    if (old.hour != widget.hour || old.places.shape != widget.places.shape) {
      _follow();
    }
    if (old.lampOut != widget.lampOut) _turnLamp();
  }

  void _turnLamp() {
    final to = widget.lampOut ? 0.0 : 1.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _burn.value = to;
    } else {
      unawaited(_burn.animateTo(to));
    }
  }

  void _follow() {
    final made = widget.places.shape;
    if (_made != made) {
      _made = made;
      unawaited(_begin());
    } else if (_turn != _beginning &&
        widget.hour != _shown &&
        widget.hour.painted) {
      unawaited(_go(widget.hour));
    }
  }

  Future<PictureRead> _read(ArtImage art) =>
      _reader.read(art, DefaultAssetBundle.of(context));

  /// The two pictures of [hour], as the first try left them.
  Future<List<PictureRead>> _readLight(BoardHour hour) {
    final art = context.skin.art;
    final shape = widget.places.shape;
    return Future.wait([
      _read(hour.plate(art, shape)),
      _read(hour.roofs(art, shape)),
    ]);
  }

  static Future<LightPictures> _whole(Future<List<PictureRead>> reads) async {
    final [plate, roofs] = await reads;
    return LightPictures(
      plate.image ?? await plate.later,
      roofs.image ?? await roofs.later,
    );
  }

  /// The pictures of [hour], both of them, read once however often they are
  /// asked for, until they are the board's ([_coming]) or let go of ([_letGo]).
  Future<LightPictures> _readFor(BoardHour hour) {
    if (_readingHour != hour) {
      _letGo();
      _readingHour = hour;
      final reads = _readLight(hour);
      _tried = reads;
      _reading = _whole(reads);
    }
    return _reading!;
  }

  void _letGo() {
    final reading = _reading;
    final drawn = _coming != null;
    _reading = null;
    _tried = null;
    _readingHour = null;
    _coming = null;
    if (reading == null) return;
    unawaited(
      reading.then(
        (pictures) =>
            drawn ? letGoWhenGone(pictures.dispose) : pictures.dispose(),
      ),
    );
  }

  /// Takes the next hour's pictures in while everything stands still, so its
  /// change begins with nothing to read. One that is lost holds nobody up.
  Future<void> _ahead() async {
    final turn = _turn;
    var told = false;
    void tell() {
      if (told || !mounted || turn != _turn) return;
      told = true;
      widget.onStill?.call(_shown);
    }

    if (_shown.next.painted) {
      final reading = _readFor(_shown.next);
      final tried = await _tried!;
      if (tried.any((read) => read.later != null)) tell();
      final coming = await reading;
      if (!mounted || turn != _turn) return;
      setState(() {
        _coming = coming;
        _light.value = 0;
      });
      await frameShown();
    }
    tell();
  }

  Future<void> _begin() async {
    final turn = _beginning = ++_turn;
    final folder = '${context.skin.art.folder}/board';
    final (light, rest) = await (
      _readLight(_shown),
      Future.wait([
        _read(ArtImage('$folder/moon.webp', pixels: const Size(250, 282))),
        _read(ArtImage('$folder/lantern.webp', pixels: const Size(264, 456))),
        _read(ArtImage('$folder/glow.webp', pixels: const Size(240, 240))),
      ]),
    ).wait;
    if (!mounted || turn != _turn) {
      for (final read in [...light, ...rest]) {
        read.image?.dispose();
        read.whenLate((image) => image.dispose());
      }
      return;
    }
    final [plate, roofs] = light;
    final [moon, lantern, glow] = rest;
    final first = _now == null;
    _beginning = 0;
    _drop();
    setState(() {
      _moon.value = 1;
      _light.value = 1;
      _swing.value = 1;
      _now = LightPictures(plate.image, roofs.image);
      _moonPicture = moon.image;
      _lantern = lantern.image;
      _glow = glow.image;
      _from = _shown;
    });
    _heal(light, rest);
    if (first) widget.onReady?.call();
    await (widget.hour != _shown && widget.hour.painted
        ? _go(widget.hour)
        : _ahead());
  }

  /// What was lost as the board came up takes its place when it comes.
  void _heal(List<PictureRead> light, List<PictureRead> rest) {
    final [plate, roofs] = light;
    final [moon, lantern, glow] = rest;
    final (made, hour) = (_made, _from);
    bool same() => _made == made && _from == hour;
    _late(
      plate,
      () => same() && _now?.plate == null,
      (image) => _now = LightPictures(image, _now?.roofs),
    );
    _late(
      roofs,
      () => same() && _now?.roofs == null,
      (image) => _now = LightPictures(_now?.plate, image),
    );
    _late(moon, () => _moonPicture == null, (image) => _moonPicture = image);
    _late(lantern, () => _lantern == null, (image) => _lantern = image);
    _late(glow, () => _glow == null, (image) => _glow = image);
  }

  void _late(
    PictureRead read,
    bool Function() missing,
    ValueSetter<ui.Image> put,
  ) => read.whenLate((image) {
    if (!mounted || !missing()) return image.dispose();
    setState(() => put(image));
  });

  Future<void> _go(BoardHour hour) async {
    if (_now == null) return;
    final turn = ++_turn;
    final ready = _coming != null && _readingHour == hour;
    final coming = await _readFor(hour);
    if (!mounted || turn != _turn) return;
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _from = _shown;
      _shown = hour;
      _coming = coming;
      _moon.value = still ? 1 : 0;
      _light.value = still ? 1 : 0;
    });
    if (!ready) await frameShown();
    if (!mounted || turn != _turn) return;
    if (!still) {
      try {
        await _moon.forward().orCancel;
        if (turn != _turn) return;
        await _light.forward().orCancel;
      } on TickerCanceled {
        return;
      }
      if (!mounted || turn != _turn) return;
    }
    final gone = _now;
    setState(() {
      _now = coming;
      _coming = null;
      _reading = null;
      _readingHour = null;
      _from = hour;
    });
    final free = letGoWhenGone(() => gone?.dispose());
    if (!still) {
      try {
        await _swing.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    await free;
    if (mounted && turn == _turn) await _ahead();
  }

  void _drop() {
    final (now, moon, lantern, glow) = (_now, _moonPicture, _lantern, _glow);
    _letGo();
    unawaited(
      letGoWhenGone(() {
        now?.dispose();
        moon?.dispose();
        lantern?.dispose();
        glow?.dispose();
      }),
    );
  }

  @override
  void dispose() {
    _turn++;
    _reader.close();
    _moon.dispose();
    _light.dispose();
    _swing.dispose();
    _burn.dispose();
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final places = widget.places;
    if (now == null) return const SizedBox.expand();
    final lamp = BoardShape.lampOn(places.size);
    return ExcludeSemantics(
      child: Stack(
        children: [
          BoardLight(
            places: places,
            now: now,
            coming: _coming,
            change: _change,
            between: Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _MoonWay(_moon, _moonPicture, places, _from, _shown),
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: BoardShape.glowOn(places.size),
            child: RepaintBoundary(
              child: RawImage(
                image: _glow,
                fit: BoxFit.fill,
                opacity: _Both(
                  _light.drive(Tween(begin: _from.glow, end: _shown.glow)),
                  _burn,
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: lamp,
            child: Flow(
              delegate: _LanternSwing(_swing, lamp.size),
              clipBehavior: Clip.none,
              children: [CustomPaint(painter: _Lantern(_burn, _lantern))],
            ),
          ),
        ],
      ),
    );
  }
}

/// The moon on its path, from one hour's place to the next's. Only the part of
/// its picture that is over the horizon is drawn, so nothing is cut off as it
/// moves.
class _MoonWay extends CustomPainter {
  _MoonWay(this.way, this.picture, this.places, this.from, this.to)
    : super(repaint: way);

  final Animation<double> way;
  final ui.Image? picture;
  final BoardPlaces places;
  final BoardHour from;
  final BoardHour to;

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture;
    if (image == null || places.moon.isEmpty) return;
    final at = Rect.fromCenter(
      center: BoardHour.moonAt(
        places,
        ui.lerpDouble(
          from.moon,
          to.moon,
          Curves.easeInOutSine.transform(way.value),
        )!,
      ),
      width: places.moon.width,
      height: places.moon.height,
    );
    final up = ((places.sky - 2 - at.top) / at.height).clamp(0.0, 1.0);
    if (up == 0) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height * up),
      Rect.fromLTWH(at.left, at.top, at.width, at.height * up),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_MoonWay old) =>
      old.places != places ||
      old.from != from ||
      old.to != to ||
      old.picture != picture;
}

/// One strength times another.
class _Both extends CompoundAnimation<double> {
  _Both(Animation<double> light, Animation<double> burn)
    : super(first: light, next: burn);

  @override
  double get value => first.value * next.value;
}

/// The lantern's picture; where it does not burn the same one, dark. By its
/// own paint, so no off-screen surface.
class _Lantern extends CustomPainter {
  _Lantern(this.burn, this.picture) : super(repaint: burn);

  final Animation<double> burn;
  final ui.Image? picture;

  static const _dark = Color(0xFF4A4E6B);

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture;
    if (image == null) return;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (burn.value < 1) {
      paint.colorFilter = ColorFilter.mode(
        Color.lerp(_dark, const Color(0xFFFFFFFF), burn.value)!,
        BlendMode.modulate,
      );
    }
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      paint,
    );
  }

  @override
  bool shouldRepaint(_Lantern old) => old.picture != picture;
}

/// The lantern on its hook: one swing that dies away.
class _LanternSwing extends FlowDelegate {
  _LanternSwing(this.way, this.size) : super(repaint: way);

  final Animation<double> way;
  final Size size;

  static const _most = 2.4 * math.pi / 180;

  @override
  void paintChildren(FlowPaintingContext context) {
    final at = way.value * BoardGround.lanternSwings.inMilliseconds;
    final angle = way.isCompleted
        ? 0.0
        : math.sin(at / 260) * _most * math.exp(-at / 650);
    context.paintChild(
      0,
      transform: Matrix4.translationValues(size.width / 2, 0, 0)
        ..rotateZ(angle)
        ..translateByDouble(-size.width / 2, 0, 0, 1),
    );
  }

  @override
  bool shouldRepaint(_LanternSwing old) => old.way != way;
}
