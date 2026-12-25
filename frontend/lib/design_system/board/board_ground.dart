import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_hour.dart';
import 'board_light.dart';
import 'board_places.dart';
import 'board_pictures.dart';
import 'frame_shown.dart';

/// What everything on the board stands on: the sky, the moon, the roofs, the
/// painted cloth and the lantern on it. One widget that stays, whatever the
/// hour.
///
/// A new [hour] comes in three movements, one after the other: the moon goes
/// to its place, the light changes, the lantern swings once and hangs still.
/// Then nothing here runs. An hour says for itself how long its light takes
/// ([BoardHour.light]) and when it begins, and a moon nobody sees move takes no
/// time. With reduced motion it is one step; so is an hour that is not the next
/// one, on a phone that comes late: it finds that hour standing there. An hour
/// not painted yet ([BoardHour.painted]) changes nothing.
///
/// A picture that is lost is asked for again until it comes ([PictureReader]):
/// the board comes up without it, and an hour waits for its own in the light
/// there is.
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
  static const lanternSwings = LanternSwing.takes;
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
    duration: BoardHour.slowly,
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

  /// The first dusk is not shown while the hour a late phone came to is read.
  var _late = false;

  /// An hour was asked for and is still being read.
  var _asked = false;

  /// Whose pictures [_now] are: not yet [_shown]'s while the light changes.
  var _lit = BoardHour.dusk;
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
    } else if (_turn == _beginning) {
      return;
    } else if (widget.hour != _shown) {
      if (widget.hour.painted) unawaited(_go(widget.hour));
    } else if (_asked) {
      unawaited(_takeBack());
    }
  }

  /// The hour asked for was taken back before it was read: it does not come.
  Future<void> _takeBack() async {
    final turn = ++_turn;
    _asked = _late = false;
    if (_lit != _shown) return _go(_shown);
    await frameShown();
    if (mounted && turn == _turn) await _ahead();
  }

  bool _isLate(BoardHour hour) => hour != _shown && hour != _shown.next;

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
    _asked = false;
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
      _late = false;
      _moon.value = 1;
      _light.value = 1;
      _swing.value = 1;
      _now = LightPictures(plate.image, roofs.image);
      _lit = _shown;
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
    final (made, lit) = (_made, _lit);
    bool same() => _made == made && _lit == lit;
    _put(
      plate,
      () => same() && _now?.plate == null,
      (image) => _now = LightPictures(image, _now?.roofs),
    );
    _put(
      roofs,
      () => same() && _now?.roofs == null,
      (image) => _now = LightPictures(_now?.plate, image),
    );
    _put(moon, () => _moonPicture == null, (image) => _moonPicture = image);
    _put(lantern, () => _lantern == null, (image) => _lantern = image);
    _put(glow, () => _glow == null, (image) => _glow = image);
  }

  void _put(
    PictureRead read,
    bool Function() missing,
    ValueSetter<ui.Image> put,
  ) => read.whenLate((image) {
    if (!mounted || !missing()) return image.dispose();
    setState(() => put(image));
  });

  /// The hour a late phone came to did not come at once: the board is seen in
  /// the light it has until it does.
  Future<void> _seenIfLost(int turn, Future<List<PictureRead>> tried) async {
    final lost = (await tried).any((read) => read.later != null);
    if (lost && mounted && turn == _turn) setState(() => _late = false);
  }

  Future<void> _go(BoardHour hour) async {
    if (_now == null) return;
    final turn = ++_turn;
    final ready = _coming != null && _readingHour == hour;
    final late = _isLate(hour);
    // Asked for again while it is read: the board is seen or not, as it was.
    if (!_asked || _readingHour != hour) {
      _late = late && _shown == BoardHour.dusk;
    }
    _asked = true;
    final reading = _readFor(hour);
    if (_late) unawaited(_seenIfLost(turn, _tried!));
    final coming = await reading;
    if (!mounted || turn != _turn) return;
    _asked = false;
    final still = late || MediaQuery.disableAnimationsOf(context);
    final moves = !still && _shown.moonGoesTo(hour);
    final lights = !still && hour.light > Duration.zero;
    setState(() {
      _late = false;
      _from = _shown;
      _shown = hour;
      _coming = coming;
      _moon.value = moves ? 0 : 1;
      _light
        ..duration = hour.light
        ..value = lights ? 0 : 1;
    });
    if (!ready) await frameShown();
    if (!mounted || turn != _turn) return;
    if (!still) {
      try {
        if (moves) {
          await _moon.animateTo(hour.lightFrom).orCancel;
          if (turn != _turn) return;
          if (hour.lightFrom < 1) unawaited(_moon.forward());
        }
        if (lights) await _light.forward().orCancel;
      } on TickerCanceled {
        return;
      }
      if (!mounted || turn != _turn) return;
    }
    final gone = _now;
    setState(() {
      _now = coming;
      _lit = hour;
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
    if (now == null || _late) return const SizedBox.expand();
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
                  painter: MoonWay(_moon, _moonPicture, places, _from, _shown),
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
                opacity: BothStrengths(
                  _light.drive(Tween(begin: _from.glow, end: _shown.glow)),
                  _burn,
                ),
              ),
            ),
          ),
          Positioned.fromRect(
            rect: lamp,
            child: Flow(
              delegate: LanternSwing(_swing, lamp.size),
              clipBehavior: Clip.none,
              children: [CustomPaint(painter: LanternPaint(_burn, _lantern))],
            ),
          ),
        ],
      ),
    );
  }
}
