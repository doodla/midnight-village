import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'icon_action.dart';
import 'paper_piece.dart';

/// Whether this phone sounds, and the tap that changes it: a loudspeaker cut
/// from paper on a small torn scrap, known without a word. Shape says which,
/// before light does: [on], two arcs beside the cone, navy on bone; off, no
/// arcs and a strip of paper laid slantwise across it, bone on navy. Still at
/// rest; never amber (the button to press) nor red (death and Werewolves).
class SoundSwitch extends StatelessWidget {
  const SoundSwitch({
    super.key,
    required this.on,
    required this.onTap,
    this.onPanel = false,
  });

  final bool on;
  final VoidCallback onTap;

  /// It lies on a navy panel (02's): its silent paper is the night's own dark,
  /// so it stands off the panel too.
  final bool onPanel;

  /// The side of what a finger can hit, of the paper, and of the sign on it.
  static const side = IconAction.side;
  static const paper = Space.xl + Space.xs;
  static const sign = Space.xl;

  /// The loudspeaker on its paper alone, for a control with a tap and a spoken
  /// word of its own (a `SettingRow`).
  static Widget mark({
    required bool on,
    required Animation<double> press,
    bool onPanel = false,
  }) => _Mark(on: on, press: press, onPanel: onPanel);

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: on,
    label: SpokenCopy.sound,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      builder: (context, press, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: side,
          child: Center(
            child: _Mark(on: on, press: press, onPanel: onPanel),
          ),
        ),
      ),
    ),
  );
}

class _Mark extends StatelessWidget {
  const _Mark({required this.on, required this.press, required this.onPanel});

  final bool on;
  final Animation<double> press;
  final bool onPanel;

  @override
  Widget build(BuildContext context) {
    final bone = PaperPiece.fillOf(context, PaperPart.scrap);
    final night = context.skin.night;
    final navy = onPanel ? night.ground : night.panel;
    final dressed = context.dress.isPaper;
    final ink = !dressed
        ? context.ground.text
        : on
        ? navy
        : bone;
    final speaker = SizedBox.square(
      dimension: SoundSwitch.paper,
      child: Center(
        child: CustomPaint(
          size: const Size.square(SoundSwitch.sign),
          painter: _SpeakerPainter(
            on: on,
            ink: ink,
            under: dressed ? navy : context.ground.ground,
            shadow: context.ground.shadow,
          ),
        ),
      ),
    );
    return dressed
        ? PaperPiece(
            part: PaperPart.scrap,
            id: #sound,
            torn: true,
            fill: on ? bone : navy,
            press: press,
            child: speaker,
          )
        : PressFade(press: press, to: IconAction.pressedInk, child: speaker);
  }
}

/// The loudspeaker, in a square of 24: filled shapes only, as scissors cut
/// them.
class _SpeakerPainter extends CustomPainter {
  const _SpeakerPainter({
    required this.on,
    required this.ink,
    required this.under,
    required this.shadow,
  });

  final bool on;
  final Color ink;

  /// The paper under it: what shows round the strip.
  final Color under;
  final Color shadow;

  static const _box = 24.0;

  static Path _cut(List<Offset> corners) => Path()..addPolygon(corners, true);

  static final _speaker = _cut(const [
    Offset(1, 8.3),
    Offset(6.2, 7.9),
    Offset(12.7, 2.2),
    Offset(13.1, 21.9),
    Offset(6.4, 16.2),
    Offset(1.3, 15.9),
  ]);

  /// A band of a ring round the cone's mouth, its ends cut straight.
  static Path _arc(double inner, double outer) {
    const mouth = Offset(11.6, 12);
    const half = math.pi / 4.4;
    return Path()
      ..arcTo(
        Rect.fromCircle(center: mouth, radius: outer),
        -half,
        half * 2,
        true,
      )
      ..arcTo(
        Rect.fromCircle(center: mouth, radius: inner),
        half,
        -half * 2,
        false,
      )
      ..close();
  }

  static final _arcs = [_arc(4.6, 6.8), _arc(9, 11.4)];

  /// Silent, the speaker stands in the middle of its paper.
  static const _middle = Offset(4.8, 0);

  static final _strip = _cut(const [
    Offset(0.9, 2.2),
    Offset(2.2, 0.8),
    Offset(23.2, 21.9),
    Offset(21.8, 23.2),
  ]);
  static final _gap = _cut(const [
    Offset(0.2, 2.9),
    Offset(2.9, 0.1),
    Offset(23.9, 21.2),
    Offset(21.1, 23.9),
  ]);
  static const _cast = Offset(0.7, 1.4);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _box);
    final paint = Paint()..color = ink;
    if (on) {
      canvas.drawPath(_speaker, paint);
      for (final arc in _arcs) {
        canvas.drawPath(arc, paint);
      }
      return;
    }
    canvas
      ..drawPath(_speaker.shift(_middle), paint)
      ..drawPath(_gap, Paint()..color = under)
      ..drawPath(_strip.shift(_cast), Paint()..color = shadow)
      ..drawPath(_strip, paint);
  }

  @override
  bool shouldRepaint(_SpeakerPainter old) =>
      old.on != on ||
      old.ink != ink ||
      old.under != under ||
      old.shadow != shadow;
}
