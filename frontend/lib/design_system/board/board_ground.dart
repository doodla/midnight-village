import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_hour.dart';
import 'board_places.dart';
import 'board_pictures.dart';

/// The two pictures of one hour's light, unpacked.
class LightPictures {
  const LightPictures(this.plate, this.roofs);

  final ui.Image? plate;
  final ui.Image? roofs;

  void dispose() {
    plate?.dispose();
    roofs?.dispose();
  }
}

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

  /// How strongly a picture is drawn to have the phone take it in before it is
  /// needed: the least that is drawn at all.
  static const unseen = 1 / 255;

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
        picture(now.roofs, roofs, null),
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
/// Then nothing here runs. With reduced motion, or for an hour whose pictures
/// were not there in time, it is one step. An hour not painted yet
/// ([BoardHour.painted]) changes nothing.
class BoardGround extends StatefulWidget {
  const BoardGround({
    super.key,
    required this.places,
    required this.hour,
    this.onReady,
    this.onStill,
  });

  final BoardPlaces places;
  final BoardHour hour;

  /// Told once, when the first hour's pictures are unpacked.
  final VoidCallback? onReady;

  /// Told each time an hour has come, everything stands still and the next
  /// hour's pictures, if it has any, are in.
  final VoidCallback? onStill;

  static const moonGoes = Duration(milliseconds: 900);
  static const lightTurns = Duration(milliseconds: 700);
  static const lanternSwings = Motion.swing;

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

  /// The coming light's strength: never nothing, so it is taken in before.
  late final _change = _light.drive(
    Tween(
      begin: BoardLight.unseen,
      end: 1.0,
    ).chain(CurveTween(curve: Curves.easeInOutSine)),
  );

  LightPictures? _now;

  /// The next light, drawn unseen from the moment it is in.
  LightPictures? _coming;
  Future<LightPictures>? _reading;
  BoardHour? _readingHour;
  ui.Image? _moonPicture;
  ui.Image? _lantern;
  ui.Image? _glow;

  late BoardHour _shown = widget.hour.painted ? widget.hour : BoardHour.dusk;
  late BoardHour _from = _shown;

  /// Which change is the latest: an older one that comes back from reading or
  /// moving stops there.
  var _turn = 0;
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
  }

  void _follow() {
    final made = widget.places.shape;
    if (_made != made) {
      _made = made;
      unawaited(_begin());
    } else if (widget.hour != _shown && widget.hour.painted) {
      unawaited(_go(widget.hour));
    }
  }

  Future<ui.Image?> _read(ArtImage art) =>
      readPicture(art, createLocalImageConfiguration(context), keep: false);

  Future<LightPictures> _pictures(BoardHour hour) async {
    final art = context.skin.art;
    final shape = widget.places.shape;
    final [plate, roofs] = await Future.wait([
      _read(hour.plate(art, shape)),
      _read(hour.roofs(art, shape)),
    ]);
    return LightPictures(plate, roofs);
  }

  /// The pictures of [hour], read once however often they are asked for, until
  /// they are the board's ([_coming]) or let go of ([_letGo]).
  Future<LightPictures> _readFor(BoardHour hour) {
    if (_readingHour != hour) {
      _letGo();
      _readingHour = hour;
      _reading = _pictures(hour);
    }
    return _reading!;
  }

  void _letGo() {
    final reading = _reading;
    _reading = null;
    _readingHour = null;
    _coming = null;
    unawaited(reading?.then((pictures) => pictures.dispose()));
  }

  /// Takes the next hour's pictures in while everything stands still, so its
  /// change begins with nothing to read.
  Future<void> _ahead() async {
    final turn = _turn;
    if (_shown.next.painted) {
      final next = await _readFor(_shown.next);
      if (!mounted || turn != _turn) return;
      setState(() {
        _coming = next;
        _light.value = 0;
      });
      await _shownOnce();
    }
    if (mounted && turn == _turn) widget.onStill?.call();
  }

  /// The next frame, drawn and on the page: only then are the pictures in it
  /// the screen's. Two are asked for, since the first may be dropped for the
  /// second; where nobody tells of drawn frames, a moment later is enough.
  Future<void> _shownOnce() async {
    final shown = Completer<void>();
    void told(List<FrameTiming> _) {
      if (!shown.isCompleted) shown.complete();
    }

    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    SchedulerBinding.instance.addTimingsCallback(told);
    final late = Timer(const Duration(milliseconds: 400), () => told(const []));
    await shown.future;
    late.cancel();
    SchedulerBinding.instance.removeTimingsCallback(told);
  }

  Future<void> _begin() async {
    final turn = ++_turn;
    final folder = '${context.skin.art.folder}/board';
    final (now, [moon, lantern, glow]) = await (
      _pictures(_shown),
      Future.wait([
        _read(ArtImage('$folder/moon.webp', pixels: const Size(250, 282))),
        _read(ArtImage('$folder/lantern.webp', pixels: const Size(264, 456))),
        _read(ArtImage('$folder/glow.webp', pixels: const Size(240, 240))),
      ]),
    ).wait;
    if (!mounted || turn != _turn) {
      now.dispose();
      moon?.dispose();
      lantern?.dispose();
      glow?.dispose();
      return;
    }
    final first = _now == null;
    _drop();
    setState(() {
      _now = now;
      _moonPicture = moon;
      _lantern = lantern;
      _glow = glow;
      _from = _shown;
    });
    if (first) widget.onReady?.call();
    await (widget.hour != _shown && widget.hour.painted
        ? _go(widget.hour)
        : _ahead());
  }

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
    if (!ready) await _shownOnce();
    if (!mounted || turn != _turn) return;
    if (!still) {
      try {
        await _moon.forward().orCancel;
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
    await WidgetsBinding.instance.endOfFrame;
    gone?.dispose();
    if (!mounted || turn != _turn) return;
    if (!still) {
      try {
        await _swing.forward(from: 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (mounted && turn == _turn) await _ahead();
  }

  void _drop() {
    _now?.dispose();
    _letGo();
    _moonPicture?.dispose();
    _lantern?.dispose();
    _glow?.dispose();
  }

  @override
  void dispose() {
    _turn++;
    _moon.dispose();
    _light.dispose();
    _swing.dispose();
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final places = widget.places;
    if (now == null) return const SizedBox.expand();
    final big = places.big;
    final moon = big ? const Size(54, 61) : const Size(36, 41);
    final lamp = big ? const Size(46, 79) : const Size(27, 46);
    final middle = places.size.width / 2;
    final lampAt = Offset(
      middle - (big ? 26 : 15),
      places.top - (big ? 21 : 13),
    );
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
                  painter: _MoonWay(
                    _moon,
                    _moonPicture,
                    places,
                    _from,
                    _shown,
                    moon,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: middle - 120,
            top: places.top - (big ? 61 : 95),
            width: 240,
            height: 240,
            child: RepaintBoundary(
              child: RawImage(
                image: _glow,
                fit: BoxFit.fill,
                opacity: _light.drive(
                  Tween(begin: _from.glow, end: _shown.glow),
                ),
              ),
            ),
          ),
          Positioned(
            left: lampAt.dx,
            top: lampAt.dy,
            width: lamp.width,
            height: lamp.height,
            child: Flow(
              delegate: _LanternSwing(_swing, lamp),
              clipBehavior: Clip.none,
              children: [
                RawImage(
                  image: _lantern,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
              ],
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
  _MoonWay(this.way, this.picture, this.places, this.from, this.to, this.moon)
    : super(repaint: way);

  final Animation<double> way;
  final ui.Image? picture;
  final BoardPlaces places;
  final BoardHour from;
  final BoardHour to;
  final Size moon;

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture;
    if (image == null) return;
    final at = Rect.fromCenter(
      center: BoardHour.moonAt(
        places,
        ui.lerpDouble(
          from.moon,
          to.moon,
          Curves.easeInOutSine.transform(way.value),
        )!,
      ),
      width: moon.width,
      height: moon.height,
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
