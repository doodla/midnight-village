import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../core/healing/healing.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import 'board_card.dart';
import 'board_hour.dart';
import 'board_light.dart';
import 'board_places.dart';
import 'board_pictures.dart';
import 'frame_shown.dart';

/// What everything on the board stands on: the sky, the moon, the roofs, the
/// painted cloth and the lamp on it. One widget that stays, whatever the
/// hour.
///
/// A new [hour] comes in two movements, one after the other: the moon goes to
/// its place, then the light changes, and with it the lamp swings once and
/// hangs still. Then nothing here runs. An hour says for itself how long its
/// light takes ([BoardHour.light]) and when it begins, and a moon nobody sees
/// move takes no time. With reduced motion it is one step; so is an hour that
/// is not the next one, on a phone that comes late: it finds that hour standing
/// there.
///
/// A picture that is lost is asked for again until it comes ([PictureReader]).
/// The board comes up without one that is lost or never answers, and an hour
/// waits for its own in the light there is.
class BoardGround extends StatefulWidget {
  const BoardGround({
    super.key,
    required this.places,
    required this.hour,
    this.next,
    this.onReady,
    this.onStill,
  });

  final BoardPlaces places;
  final BoardHour hour;

  /// The hour that is taken in ahead of its time; null: the one after [hour].
  final BoardHour? next;

  /// Told once, when there is a village to be seen: the board painted in an
  /// hour's light is in, or was lost.
  final VoidCallback? onReady;

  /// Told each time an hour has come, everything stands still and the next
  /// hour's pictures, if it has any, are in or did not come at once; told
  /// again of the same hour where another [next] is read.
  final ValueChanged<BoardHour>? onStill;

  static ArtImage moon(ArtSet art) =>
      ArtImage('${art.folder}/board/moon.webp', pixels: const Size(250, 282));

  static const moonGoes = Duration(milliseconds: 900);
  static const lanternSwings = LanternSwing.takes;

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

  late BoardHour _shown = widget.hour;
  late BoardHour _from = _shown;

  /// Which change is the latest: an older one that comes back from reading or
  /// moving stops there.
  var _turn = 0;

  /// The turn in which the pictures of another shape are being read: an hour
  /// that comes meanwhile waits for them, or it would come in the old shape's.
  var _beginning = 0;

  /// The light there is is not shown: the first dusk while the hour a late
  /// phone came to is read, and the last game's hour while the next one's dusk
  /// is.
  var _late = false;

  /// How long it is not shown at most: as long as anything here waits for a
  /// slow picture.
  Timer? _hidden;

  /// Ends the wait for another shape's pictures ([_atMost]); and it has lasted
  /// as long as anything here waits for a slow picture.
  VoidCallback? _enough;
  var _slow = false;

  /// [BoardGround.onReady] was told.
  var _ready = false;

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
    } else if (old.next != widget.next && _standsStill) {
      _turn++;
      unawaited(_ahead());
    }
  }

  /// Nothing changes or is waited for: only the next hour's pictures may still
  /// be on their way.
  bool get _standsStill =>
      _turn != _beginning &&
      !_asked &&
      widget.hour == _shown &&
      _lit == _shown &&
      !_swing.isAnimating &&
      _now?.plate != null;

  void _follow() {
    final made = widget.places.shape;
    if (_made != made) {
      final first = _made == null;
      _made = made;
      unawaited(first ? _comeUp() : _reshape());
    } else if (_turn == _beginning) {
      if (_slow && widget.hour != _shown) _enough?.call();
    } else if (widget.hour != _shown) {
      unawaited(_go(widget.hour));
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

  /// The pictures of [hour], each as its first try leaves it.
  List<Future<PictureRead>> _readLight(BoardHour hour) => [
    for (final art in hour.pictures(context.skin.art, widget.places.shape))
      _read(art),
  ];

  static Future<LightPictures> _whole(Future<List<PictureRead>> reads) async {
    final all = <ui.Image?>[];
    for (final (:image, :later) in await reads) {
      all.add(image ?? await later);
    }
    return LightPictures(all);
  }

  /// The pictures of [hour], all of them, read once however often they are
  /// asked for, until they are the board's ([_coming]) or let go of ([_letGo]).
  Future<LightPictures> _readFor(BoardHour hour) {
    if (_readingHour != hour) {
      _letGo();
      _readingHour = hour;
      final reads = Future.wait(_readLight(hour));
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

    final next = widget.next;
    final reading = _readFor(
      next == null || next == _shown ? _shown.next : next,
    );
    final tried = await _tried!;
    if (tried.any((read) => read.later != null)) tell();
    final coming = await reading;
    if (!mounted || turn != _turn) return;
    setState(() {
      _coming = coming;
      _light.value = 0;
    });
    await frameShown();
    tell();
  }

  Future<PictureRead> _readMoon() => _read(BoardGround.moon(context.skin.art));

  void _seen() {
    if (_ready) return;
    _ready = true;
    widget.onReady?.call();
  }

  /// The board comes up: each picture of its first light is drawn as it comes.
  Future<void> _comeUp() async {
    final turn = ++_turn;
    _lit = _shown;
    _now = const LightPictures([null, null, null]);
    final [plate, ...others] = _putLight(_readLight(_shown));
    await Future.wait([
      plate.then((_) {
        if (mounted) _seen();
      }),
      ...others,
      _readMoon().then(_putMoon),
    ]);
    if (mounted && turn == _turn) await _ahead();
  }

  /// The board in another shape: in the one it has until all of that is in. Of
  /// a slow one the painting is enough, or an hour that waits for it.
  Future<void> _reshape() async {
    final turn = _beginning = ++_turn;
    _asked = false;
    final light = _readLight(_shown);
    final moon = _readMoon();
    await _atMost(Future.wait([...light, moon]), painting: light.first);
    if (!mounted || turn != _turn) {
      for (final reading in [...light, moon]) {
        unawaited(
          reading.then((read) {
            read.image?.dispose();
            read.whenLate((image) => image.dispose());
          }),
        );
      }
      return;
    }
    _beginning = 0;
    _drop();
    setState(() {
      _late = false;
      _moon.value = 1;
      _light.value = 1;
      _swing.value = 1;
      _now = const LightPictures([null, null, null]);
      _lit = _shown;
      _moonPicture = null;
      _from = _shown;
    });
    final [plate, ...] = _putLight(light);
    // Nobody was let see the board yet: its first painting hangs.
    unawaited(
      plate.then((_) {
        if (mounted) _seen();
      }),
    );
    unawaited(moon.then(_putMoon));
    await (widget.hour != _shown ? _go(widget.hour) : _ahead());
  }

  /// Until [reads] are all in. Once that takes longer than anything here waits
  /// for a slow picture, until the [painting] was tried or another hour waits.
  Future<void> _atMost(Future<void> reads, {required Future<void> painting}) {
    _enough?.call();
    _slow = false;
    final over = Completer<void>();
    late final Timer slow;
    void enough() {
      slow.cancel();
      if (!over.isCompleted) over.complete();
    }

    slow = Timer(const HealTiming().firstRetry, () {
      _slow = true;
      if (widget.hour != _shown) return enough();
      unawaited(painting.then((_) => enough()));
    });
    _enough = enough;
    unawaited(reads.then((_) => enough()));
    return over.future;
  }

  /// The light there is: each of its pictures takes its place when it comes.
  List<Future<void>> _putLight(List<Future<PictureRead>> light) {
    final (made, lit) = (_made, _lit);
    return [
      for (final (i, reading) in light.indexed)
        reading.then(
          (read) => _put(
            read,
            () => _made == made && _lit == lit && _now?.all[i] == null,
            (image) => _now = _now!.having(i, image),
          ),
        ),
    ];
  }

  void _putMoon(PictureRead read) =>
      _put(read, () => _moonPicture == null, (image) => _moonPicture = image);

  void _put(
    PictureRead read,
    bool Function() missing,
    ValueSetter<ui.Image> put,
  ) {
    void take(ui.Image image) {
      if (!mounted || !missing()) return image.dispose();
      setState(() => put(image));
    }

    if (read.image case final image?) take(image);
    read.whenLate(take);
  }

  /// The hour a late phone came to did not come at once: the board is seen in
  /// the light it has until it does.
  Future<void> _seenIfLost(int turn, Future<List<PictureRead>> tried) async {
    final lost = (await tried).any((read) => read.later != null);
    if (lost && mounted && turn == _turn) _unhide();
  }

  void _unhide() {
    _hidden?.cancel();
    if (_late) setState(() => _late = false);
  }

  Future<void> _go(BoardHour hour) async {
    if (_now == null) return;
    final turn = ++_turn;
    final ready = _coming != null && _readingHour == hour;
    final late = _isLate(hour);
    // Asked for again while it is read: the board is seen or not, as it was.
    if (!_asked || _readingHour != hour) {
      _late = late && (_shown == BoardHour.dusk || hour == BoardHour.dusk);
      _hidden?.cancel();
      if (_late) _hidden = Timer(const HealTiming().firstRetry, _unhide);
    }
    _asked = true;
    final reading = _readFor(hour);
    if (_late) unawaited(_seenIfLost(turn, _tried!));
    final coming = await reading;
    if (!mounted || turn != _turn) return;
    _asked = false;
    _seen();
    final still = late || MediaQuery.disableAnimationsOf(context);
    // A moon needs a village to come up over.
    final moves = !still && _now!.plate != null && _shown.moonGoesTo(hour);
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
        if (lights) {
          unawaited(_swing.forward(from: 0));
          await _light.forward().orCancel;
        }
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
        await _swing.forward(from: lights ? null : 0).orCancel;
      } on TickerCanceled {
        return;
      }
    }
    await free;
    if (mounted && turn == _turn) await _ahead();
  }

  void _drop() {
    final (now, moon) = (_now, _moonPicture);
    _letGo();
    unawaited(
      letGoWhenGone(() {
        now?.dispose();
        moon?.dispose();
      }),
    );
  }

  @override
  void dispose() {
    _turn++;
    _hidden?.cancel();
    _enough?.call();
    _reader.close();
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
    if (now == null || _late) return const SizedBox.expand();
    return ExcludeSemantics(
      child: Stack(
        children: [
          BoardLight(
            places: places,
            now: now,
            coming: _coming,
            change: _change,
            swing: _swing,
            between: Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: MoonWay(_moon, _moonPicture, places, _from, _shown),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
