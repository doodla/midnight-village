import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../feel/press.dart';

import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'paper_piece.dart';
import 'you_seal.dart';

/// "My night" at rest (08's square): a folded note of bone paper, the same on
/// every phone, its flap sealed with this player's own wax ([YouSeal]) and its
/// words at its foot. What is in it shows only while it is held (the screen's
/// [HoldToReveal], drawn on the board), so the note itself never holds a
/// secret. It presses the frame a finger lands (`Pressable`).
/// [pressed]: while what it holds is shown (held) it lies sunk into its
/// shadow; a hold takes over from the finger's press with no seam, and the
/// note springs back as it is let go.
/// [stir]: the flap swings open with its seal, shows the letter inside, and
/// falls shut, once each time the number goes up (and once as it is first
/// built, when it is above 0): the gesture taught by doing it, never in words
/// (reduce motion: open, then shut, with nothing in between). The flap is a
/// fold of the same paper (filled shapes, no line). Plain, it is its words.
/// [low]: the same note where height is short: a shallow flap along the same
/// top edge, the seal on it at the left, the words in the middle.
class SealedNote extends StatefulWidget {
  const SealedNote({
    super.key,
    required this.label,
    required this.token,
    this.pressed = false,
    this.stir = 0,
    this.open = false,
    this.low = false,
    this.slim = false,
  });

  final String label;

  /// This player's sigil, pressed in the seal.
  final TokenId? token;
  final bool pressed;
  final int stir;

  /// The letter is out (lying open on the board, or held): the flap stands
  /// open, and falls shut as this ends.
  final bool open;
  final bool low;

  /// [low], and no taller than its words and its seal: while it is held on a
  /// short board, what it shows has the room.
  final bool slim;

  /// The note's size at text 1: it grows with its words.
  static const size = Size(200, 74);

  /// The same, [low]: as low as a finger's target may be, and wider, since the
  /// seal stands beside the words.
  static const lowSize = Size(232, Sizes.finger);

  /// The flap's depth, of the note's height at rest.
  static const flapShare = 0.5;

  /// The same, [low]: clear of the words beside the seal.
  static const lowFlap = Space.md;

  /// Over the words of a [slim] note: their letters are clear of the open flap.
  static const _slimOver = Space.sm;

  /// The wax seal across.
  static const seal = 28.0;

  /// How far round its fold the flap swings as it stirs (past upright, so its
  /// inside shows and the seal is behind it).
  static const swing = 125 * math.pi / 180;

  /// The stir: open, a breath to see it open, and shut.
  static const opens = Duration(milliseconds: 220);
  static const stands = Duration(milliseconds: 170);
  static const shuts = Duration(milliseconds: 260);
  static final stirTime = opens + stands + shuts;

  /// The note's height for its words at the phone's text size.
  static double heightOf(
    BuildContext context,
    TextStyle style, {
    bool low = false,
    bool slim = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: ' ', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final line = painter.height;
    painter.dispose();
    if (low && slim) {
      return math.max(seal, _slimOver + line) + 2 * Space.hairline;
    }
    if (low) return math.max(lowSize.height, line + 2 * Space.sm);
    return math.max(
      size.height,
      size.height * flapShare + seal / 2 + Space.xs + line + Space.sm,
    );
  }

  @override
  State<SealedNote> createState() => _SealedNoteState();
}

class _SealedNoteState extends State<SealedNote> with TickerProviderStateMixin {
  late final _stir = AnimationController(
    vsync: this,
    duration: SealedNote.stirTime,
    // A cut open and a cut shut still take the time to be seen.
    animationBehavior: AnimationBehavior.preserve,
  );

  /// How far open the flap was, of its swing, as the stir began: a tap while
  /// it falls shut opens it from there.
  var _from = 0.0;

  /// How far open it was as it began to fall.
  var _peak = 1.0;

  /// Where in the stir the flap is open, and where it begins to fall.
  static final double _opened =
      SealedNote.opens.inMicroseconds / SealedNote.stirTime.inMicroseconds;
  static final double _falls =
      1 - SealedNote.shuts.inMicroseconds / SealedNote.stirTime.inMicroseconds;

  /// How far open the flap is now, of its swing.
  double get _open {
    final t = _stir.value;
    if (!_stir.isAnimating && (t == 0 || t == 1)) return 0;
    if (MediaQuery.disableAnimationsOf(context)) return 1;
    return t < _opened
        ? _from + (1 - _from) * Motion.curve.transform(t / _opened)
        : t < _falls
        ? 1
        : _peak * (1 - Motion.fall.transform((t - _falls) / (1 - _falls)));
  }

  // Unbounded: the spring back dips just under rest.
  late final _shown = AnimationController.unbounded(
    vsync: this,
    value: widget.pressed ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    if (widget.open) {
      _stir.value = _opened;
    } else if (widget.stir > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void didUpdateWidget(SealedNote old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) {
      _stand(widget.open);
    } else if (widget.stir > old.stir) {
      _play();
    }
    if (widget.pressed != old.pressed) _sink(widget.pressed);
  }

  /// Sunk while shown: from where the finger's press stands, so a hold that
  /// takes over from it moves nothing.
  void _sink(bool shown) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = shown ? 1 : 0;
      return;
    }
    if (shown) {
      _shown.value = math.max(_shown.value, _finger?.value ?? 0);
      _shown.animateTo(1, duration: Motion.press, curve: Motion.curve);
    } else {
      _shown.animateTo(0, duration: Motion.quick, curve: Motion.land);
    }
  }

  void _play() {
    if (!mounted) return;
    _from = _open;
    _peak = 1;
    _stir.forward(from: 0);
  }

  /// The letter comes out, or goes in.
  void _stand(bool open) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _stir.value = open ? _opened : 0;
    } else if (open) {
      _from = _open;
      _stir
        ..value = 0
        ..animateTo(_opened, duration: SealedNote.opens, curve: Curves.linear);
    } else {
      _peak = _open;
      _stir.forward(from: _falls);
    }
  }

  @override
  void dispose() {
    _stir.dispose();
    _shown.dispose();
    super.dispose();
  }

  /// The finger's press, while the note is built under one.
  Animation<double>? _finger;

  @override
  Widget build(BuildContext context) => Pressable(
    builder: (context, press, _) {
      _finger = press;
      return _note(context, _Deeper(press, _shown));
    },
  );

  Widget _note(BuildContext context, Animation<double> press) {
    final skin = context.skin;
    final paper = context.dress.isPaper;
    final style = skin.typography.buttonLabel.copyWith(
      color: paper
          ? PaperPiece.inkOf(context, PaperPart.scrap)
          : context.ground.text,
    );
    final words = FitLine(widget.label, style: style);
    if (!paper) {
      return PressFade(press: press, to: skin.dimmed, child: words);
    }
    final low = widget.low;
    final height = SealedNote.heightOf(
      context,
      style,
      low: low,
      slim: widget.slim,
    );
    final flap = low
        ? SealedNote.lowFlap
        : SealedNote.size.height * SealedNote.flapShare;
    final side = low ? SealedNote.seal + 2 * Space.md : Space.sm;
    const half = SealedNote.seal / 2;
    final fill = PaperPiece.fillOf(context, PaperPart.scrap);
    final fold = Color.lerp(fill, skin.paper.text, skin.parts.foldShade)!;
    final face = Color.lerp(fill, context.ground.text, skin.parts.flapLight)!;
    final inside = skin.night.ground;
    return SizedBox(
      width: (low ? SealedNote.lowSize : SealedNote.size).width,
      height: height,
      child: PaperPiece(
        part: PaperPart.scrap,
        id: 'sealed_note',
        press: press,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: side,
              right: side,
              top: widget.slim
                  ? SealedNote._slimOver
                  : low
                  ? 0
                  : null,
              bottom: low ? 0 : Space.sm,
              child: Center(child: words),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: flap,
              child: AnimatedBuilder(
                animation: _stir,
                builder: (context, seal) {
                  // Seen from the front, the flap's depth is its cosine.
                  final depth = math.cos(SealedNote.swing * _open);
                  return Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      CustomPaint(
                        painter: _FlapPainter(
                          fold: fold,
                          face: face,
                          inside: inside,
                          depth: depth,
                          shallow: low,
                        ),
                      ),
                      if (depth > 0)
                        Positioned(
                          left: low ? Space.md : 0,
                          right: low ? null : 0,
                          // Low, it is wax over the flap's edge, in the
                          // note's middle.
                          top: (low ? height / 2 : flap) * depth - half,
                          child: Center(
                            child: Transform.scale(scaleY: depth, child: seal),
                          ),
                        ),
                    ],
                  );
                },
                child: YouSeal(token: widget.token, size: SealedNote.seal),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whichever of two presses is further from rest: the finger's, or the
/// note's own while it is shown (each keeps its spring).
class _Deeper extends CompoundAnimation<double> {
  _Deeper(Animation<double> finger, Animation<double> shown)
    : super(first: finger, next: shown);

  @override
  double get value =>
      first.value.abs() >= next.value.abs() ? first.value : next.value;
}

/// The flap: a fold of the note's own paper from its top corners to its
/// middle, a hair lighter, with the fold's shade under it. [depth]: how far
/// down its point is, of its height: 1 shut, less as it swings open over the
/// dark [inside] and the letter in it, below 0 past upright (its other side, in the fold's shade).
/// Filled shapes only.
class _FlapPainter extends CustomPainter {
  const _FlapPainter({
    required this.fold,
    required this.face,
    required this.inside,
    required this.depth,
    required this.shallow,
  });

  final Color fold;
  final Color face;
  final Color inside;
  final double depth;

  /// Cut straight along its edge, not to a point.
  final bool shallow;

  /// How far down inside the letter's top edge lies.
  static const _letter = 0.3;

  @override
  void paint(Canvas canvas, Size size) {
    Path flap(double point) => Path()
      ..moveTo(Space.xxs, 0)
      ..lineTo(size.width - Space.xxs, 0)
      ..lineTo(shallow ? size.width - Space.lg : size.width / 2, point)
      ..lineTo(shallow ? Space.lg : size.width / 2, point)
      ..close();
    if (depth < 1) {
      canvas
        ..drawPath(flap(size.height), Paint()..color = inside)
        ..save()
        ..clipPath(flap(size.height))
        ..drawRect(
          Rect.fromLTRB(0, size.height * _letter, size.width, size.height),
          Paint()..color = fold,
        )
        ..restore();
    }
    final point = size.height * depth;
    if (depth > 0) {
      canvas
        ..drawPath(flap(point + Space.hairline), Paint()..color = fold)
        ..drawPath(flap(point), Paint()..color = face);
    } else {
      canvas.drawPath(flap(point), Paint()..color = fold);
    }
  }

  @override
  bool shouldRepaint(_FlapPainter old) =>
      old.fold != fold ||
      old.face != face ||
      old.inside != inside ||
      old.depth != depth ||
      old.shallow != shallow;
}
