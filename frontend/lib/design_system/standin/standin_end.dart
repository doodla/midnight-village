import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../layout/space.dart';
import '../models/role.dart';
import '../night/night_pick.dart';
import '../skin/art_set.dart';
import '../skin/card_back_scope.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'standin_layout.dart';
import 'standin_paint.dart';

/// The board's picture. Told another, it fades that one in over the one that
/// is up, once it is decoded, then keeps it alone. One fade at a time: a
/// picture told during a fade waits for its end.
class StandinLight extends StatefulWidget {
  const StandinLight({
    super.key,
    required this.pictures,
    required this.slices,
    required this.art,
    required this.onLit,
  });

  final StandinPictures pictures;
  final List<BoardSlice> slices;
  final ArtImage art;

  /// [art] is up alone, after a fade.
  final VoidCallback onLit;

  @override
  State<StandinLight> createState() => StandinLightState();
}

class StandinLightState extends State<StandinLight>
    with SingleTickerProviderStateMixin {
  late final _light = AnimationController(vsync: this, duration: Motion.carry);
  late ArtImage _up = widget.art;

  /// The picture coming in.
  ArtImage? next;

  @override
  void initState() {
    super.initState();
    widget.pictures.addListener(_come);
  }

  @override
  void didUpdateWidget(StandinLight oldWidget) {
    super.didUpdateWidget(oldWidget);
    _come();
  }

  @override
  void dispose() {
    widget.pictures.removeListener(_come);
    _light.dispose();
    super.dispose();
  }

  void _come() {
    final art = widget.art;
    if (next != null || art == _up || widget.pictures[art] == null) return;
    setState(() => next = art);
    unawaited(_fade());
  }

  Future<void> _fade() async {
    if (Motion.within(context, Motion.carry) > Duration.zero) {
      await _light.forward(from: 0).orCancel.catchError((_) {});
    }
    if (!mounted) return;
    setState(() {
      _up = next!;
      next = null;
    });
    if (_up == widget.art) {
      widget.onLit();
    } else {
      _come();
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: BoardPaint(widget.pictures, widget.slices, _up),
          ),
        ),
        if (next case final next?)
          RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: BoardPaint(
                widget.pictures,
                widget.slices,
                next,
                light: _light,
              ),
            ),
          ),
      ],
    ),
  );
}

/// What the results say of one player's card.
typedef EndFace = ({RoleId role, bool hanged});

/// The end's cards, one at each friend's place and this phone's own. Every
/// side of every card is one picture made ahead at the size it is shown, one a
/// frame: the backs in the vote, the fronts only once the results are here
/// ([faces]). Told to [go], the hanged turn first, then the others.
class StandinCards extends StatefulWidget {
  const StandinCards({
    super.key,
    required this.layout,
    required this.pictures,
    required this.seats,
    required this.boxes,
    required this.faces,
    required this.go,
    required this.onReady,
  });

  final StandinLayout layout;
  final StandinPictures pictures;
  final List<NightSeat> seats;
  final List<Rect> boxes;

  /// By player id; null until the server's results are here.
  final Map<int, EndFace>? faces;
  final bool go;

  /// Both sides of every card are made.
  final VoidCallback onReady;

  @override
  State<StandinCards> createState() => StandinCardsState();
}

class StandinCardsState extends State<StandinCards>
    with SingleTickerProviderStateMixin {
  late final turn = AnimationController(vsync: this);

  /// The sides made so far, by the card's place in the list.
  final backs = <int, ui.Image>{};
  final fronts = <int, ui.Image>{};

  var _making = false;
  var _told = false;
  var _starts = const <Duration>[];

  @override
  void initState() {
    super.initState();
    widget.pictures.addListener(_make);
    _make();
  }

  @override
  void didUpdateWidget(StandinCards oldWidget) {
    super.didUpdateWidget(oldWidget);
    _make();
    if (widget.go && !oldWidget.go) _turn();
  }

  @override
  void dispose() {
    widget.pictures.removeListener(_make);
    turn.dispose();
    for (final image in [...backs.values, ...fronts.values]) {
      image.dispose();
    }
    super.dispose();
  }

  void _turn() {
    final faces = widget.faces!;
    final starts = List.filled(widget.seats.length, Duration.zero);
    bool hanged(int i) => faces[widget.seats[i].id]?.hanged ?? false;
    final order = [
      for (final (i, _) in widget.seats.indexed)
        if (hanged(i)) i,
      for (final (i, _) in widget.seats.indexed)
        if (!hanged(i)) i,
    ];
    var at = Duration.zero;
    for (final (n, i) in order.indexed) {
      if (n > 0) {
        at += hanged(order[n - 1]) && !hanged(i)
            ? Motion.reveal
            : Motion.foldStagger;
      }
      starts[i] = at;
    }
    _starts = starts;
    turn.duration = at + Motion.reveal;
    if (Motion.within(context, Motion.reveal) == Duration.zero) {
      turn.value = 1;
    } else {
      unawaited(turn.forward(from: 0).orCancel.catchError((_) {}));
    }
  }

  /// The next side to make, or null while there is none, or its art is not
  /// decoded yet.
  (Map<int, ui.Image>, int, void Function(Canvas))? _next() {
    for (final (i, seat) in widget.seats.indexed) {
      if (backs.containsKey(i)) continue;
      final art = context.cardBack;
      if (widget.pictures[art] == null) return null;
      return (backs, i, (canvas) => _draw(canvas, art, seat.name));
    }
    final faces = widget.faces;
    if (faces == null) return null;
    for (final (i, seat) in widget.seats.indexed) {
      if (fronts.containsKey(i)) continue;
      final role = faces[seat.id]?.role;
      final art = role == null ? context.cardBack : context.roleArt(role);
      if (widget.pictures[art] == null) return null;
      return (fronts, i, (canvas) => _draw(canvas, art, seat.name, role));
    }
    return null;
  }

  Future<void> _make() async {
    if (_making) return;
    _making = true;
    while (true) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final next = _next();
      if (next == null) break;
      final (sides, i, draw) = next;
      final image = await _made(draw);
      if (!mounted) {
        image.dispose();
        return;
      }
      sides[i] = image;
    }
    _making = false;
    if (_told || fronts.length < widget.seats.length) return;
    _told = true;
    widget.onReady();
  }

  /// [draw] as pixels: read back, so nothing of it is left to draw or lay out
  /// when the card is first shown.
  Future<ui.Image> _made(void Function(Canvas) draw) async {
    final ratio = widget.layout.ratio;
    final size = widget.boxes.first.size;
    final width = (size.width * ratio).ceil();
    final height = ((size.height + TurnPaint.under) * ratio).ceil();
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(ratio));
    final picture = recorder.endRecording();
    final drawn = await picture.toImage(width, height);
    picture.dispose();
    final bytes = await drawn.toByteData();
    drawn.dispose();
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      bytes!.buffer.asUint8List(),
      width,
      height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  void _draw(Canvas canvas, ArtImage art, String name, [RoleId? role]) {
    final skin = context.skin;
    final red = role?.team == TeamId.werewolf;
    final words = skin.typography.tag.copyWith(
      color: red ? skin.paper.onDanger : skin.paper.text,
    );
    TextPainter laid(String text) => TextPainter(
      text: TextSpan(text: text, style: words),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout();
    final above = laid(StandinLayout.wordsOf(name));
    final below = role == null ? null : laid(role.displayName);
    drawCard(
      canvas,
      Offset.zero & widget.boxes.first.size,
      widget.pictures[art],
      art.focus,
      red ? skin.paper.danger : skin.paper.ground,
      above: above,
      below: below,
    );
    above.dispose();
    below?.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.go
      ? CustomPaint(
          size: Size.infinite,
          painter: TurnPaint(this, widget.boxes, _starts),
        )
      : const SizedBox.shrink();
}

/// The cards, each narrowed to its middle and out again on its other side:
/// one ready picture a card, nothing else.
class TurnPaint extends CustomPainter {
  TurnPaint(this.cards, this.boxes, this.starts) : super(repaint: cards.turn);

  final StandinCardsState cards;
  final List<Rect> boxes;
  final List<Duration> starts;

  /// The shadow's room under a card, in its picture.
  static const under = 4.0;

  static final _ready = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final now = cards.turn.duration! * cards.turn.value;
    for (final (i, box) in boxes.indexed) {
      final turned =
          ((now - starts[i]).inMicroseconds / Motion.reveal.inMicroseconds)
              .clamp(0.0, 1.0);
      final wide = math.cos(math.pi * turned);
      final image = (wide > 0 ? cards.backs : cards.fronts)[i];
      if (image == null) continue;
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(
          center: box.center.translate(0, under / 2),
          width: box.width * wide.abs(),
          height: box.height + under,
        ),
        _ready,
      );
    }
  }

  @override
  bool shouldRepaint(TurnPaint old) =>
      old.boxes != boxes || old.starts != starts;
}
