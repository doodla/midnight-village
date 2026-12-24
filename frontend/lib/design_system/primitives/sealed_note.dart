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
/// [stir]: the seal lifts off the flap and settles,
/// once each time the number goes up (and once as it is first built, when
/// it is above 0): the gesture taught by doing it,
/// never in words (none under reduce motion). The flap is a fold of the same
/// paper (filled shapes, no line). Plain, it is its words.
/// [low]: the same note where height is short: the flap folds in from its
/// side, the seal on the flap's point and the words beside it.
class SealedNote extends StatefulWidget {
  const SealedNote({
    super.key,
    required this.label,
    required this.token,
    this.pressed = false,
    this.stir = 0,
    this.low = false,
    this.slim = false,
  });

  final String label;

  /// This player's sigil, pressed in the seal.
  final TokenId? token;
  final bool pressed;
  final int stir;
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

  /// The wax seal across.
  static const seal = 28.0;

  /// How far, and how much turned, the seal lifts as it stirs.
  static const lift = Space.sm;
  static const turn = -9 * math.pi / 180;

  /// The stir: up and back.
  static const stirTime = Duration(milliseconds: 900);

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
    if (low && slim) return math.max(seal, line) + 2 * Space.hairline;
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
  );

  // Unbounded: the spring back dips just under rest.
  late final _shown = AnimationController.unbounded(
    vsync: this,
    value: widget.pressed ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    if (widget.stir > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void didUpdateWidget(SealedNote old) {
    super.didUpdateWidget(old);
    if (widget.stir > old.stir) _play();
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
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _stir.forward(from: 0);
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
    final flap = SealedNote.size.height * SealedNote.flapShare;
    const half = SealedNote.seal / 2;
    final fill = PaperPiece.fillOf(context, PaperPart.scrap);
    final fold = Color.lerp(fill, skin.paper.text, skin.parts.foldShade)!;
    final face = Color.lerp(fill, context.ground.text, skin.parts.flapLight)!;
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
              left: 0,
              right: low ? null : 0,
              top: 0,
              bottom: low ? 0 : null,
              width: low ? flap : null,
              height: low ? null : flap,
              child: RotatedBox(
                quarterTurns: low ? 3 : 0,
                child: CustomPaint(
                  painter: _FlapPainter(fold: fold, face: face),
                ),
              ),
            ),
            Positioned(
              left: low ? flap + half + Space.sm : Space.sm,
              right: Space.sm,
              top: low ? 0 : null,
              bottom: low ? 0 : Space.sm,
              child: Center(child: words),
            ),
            Positioned(
              left: low ? flap - half : 0,
              right: low ? null : 0,
              top: low ? 0 : flap - half,
              bottom: low ? 0 : null,
              child: Center(
                child: AnimatedBuilder(
                  animation: _stir,
                  builder: (context, child) {
                    // Up, a little turned, and back: a sine over the stir.
                    final t = math.sin(_stir.value * math.pi);
                    return Transform.translate(
                      offset: Offset(0, -SealedNote.lift * t),
                      child: Transform.rotate(
                        angle: SealedNote.turn * t,
                        child: child,
                      ),
                    );
                  },
                  child: YouSeal(token: widget.token, size: SealedNote.seal),
                ),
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
/// middle, a hair lighter, with the fold's shade under it. Filled shapes only.
class _FlapPainter extends CustomPainter {
  const _FlapPainter({required this.fold, required this.face});

  final Color fold;
  final Color face;

  @override
  void paint(Canvas canvas, Size size) {
    Path flap(double drop) => Path()
      ..moveTo(Space.xxs, 0)
      ..lineTo(size.width - Space.xxs, 0)
      ..lineTo(size.width / 2, size.height + drop)
      ..close();
    canvas
      ..drawPath(flap(Space.hairline), Paint()..color = fold)
      ..drawPath(flap(0), Paint()..color = face);
  }

  @override
  bool shouldRepaint(_FlapPainter old) => old.fold != fold || old.face != face;
}
