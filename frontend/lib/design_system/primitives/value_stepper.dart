import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../feel/press.dart';
import '../feel/press_paint.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'finger_hold.dart';
import 'fit_line.dart';
import 'paper_piece.dart';

/// A value between a minus and a plus (S03: the number of players, each
/// length): the glyphs are round outlined buttons of the reading floor's 44,
/// the value in the heading face (or the action face, [small]) between them, as wide as [widest] so the
/// glyphs never move as it changes. A glyph with nothing to do (the value at
/// its end of the range: [onLower] or [onHigher] null) is drawn off. The
/// glyphs are spoken as [lowerLabel] and [higherLabel]; the value as itself.
/// With [onRunning] a glyph held down runs on, a step every [Motion.again],
/// until the finger lifts or slides off or the range ends.
class ValueStepper extends StatelessWidget {
  const ValueStepper({
    super.key,
    required this.value,
    required this.widest,
    required this.lowerLabel,
    required this.higherLabel,
    this.onLower,
    this.onHigher,
    this.onRunning,
    this.quiet = false,
    this.small = false,
  });

  final String value;

  /// The widest value this stepper shows, for its width.
  final String widest;
  final String lowerLabel;
  final String higherLabel;
  final VoidCallback? onLower;
  final VoidCallback? onHigher;

  /// True before the first step of a held glyph, false after its last: the
  /// steps between are one change, settled then. Null: a hold does nothing
  /// more than a tap.
  final ValueChanged<bool>? onRunning;

  /// The value drawn in the quiet ink (a setting that does nothing tonight).
  final bool quiet;

  /// The value in the action face, not the heading: one of a list of
  /// settings (the lengths), where the names need the room.
  final bool small;

  /// The glyph buttons' side: the reading floor's touch target.
  static const glyph = Sizes.touch;

  TextStyle _style(BuildContext context) {
    final type = context.skin.typography;
    return (small ? type.action : type.heading).copyWith(
      color: quiet ? context.ground.quietText : context.ground.text,
    );
  }

  static double _valueWidth(
    BuildContext context,
    String widest,
    TextStyle style,
  ) => SetWords.of(context, widest, style).width + Space.xs;

  /// A column can reserve one width before building its individual values.
  static double widthFor(
    BuildContext context,
    String widest,
    TextStyle style,
  ) => 2 * glyph + 2 * Space.xs + _valueWidth(context, widest, style);

  /// The width the stepper takes when it has room ([widest] at full size).
  double naturalWidth(BuildContext context) =>
      widthFor(context, widest, _style(context));

  Widget _backed(BuildContext context, Widget value) => !context.dress.isPaper
      ? value
      : PaperPiece(
          part: PaperPart.well,
          id: #value,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.xxs),
            child: value,
          ),
        );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      // Narrower than its natural width: the value is set smaller, the
      // glyphs keep their touch size.
      final full = _valueWidth(context, widest, _style(context));
      final width = room.hasBoundedWidth
          ? (room.maxWidth - 2 * glyph - 2 * Space.xs).clamp(0.0, full)
          : full;
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.xs,
        children: [
          _Glyph(
            icon: Icons.remove,
            label: lowerLabel,
            onTap: onLower,
            onRunning: onRunning,
          ),
          // Dressed up, on a backing of the ground, so the value stays readable
          // over the village behind (the moon passes under it on some phones).
          _backed(
            context,
            SizedBox(
              width: width,
              child: FitLine(value, style: _style(context)),
            ),
          ),
          _Glyph(
            icon: Icons.add,
            label: higherLabel,
            onTap: onHigher,
            onRunning: onRunning,
          ),
        ],
      );
    },
  );
}

/// A setting's name and its [stepper] (S03): side by side, the name
/// wrapping between words; where the name's longest word would not fit
/// beside the stepper (a narrow phone, large text), the name over it and the
/// stepper at the end. [beside] decides it for a list that must stay even
/// (every row one way, [fitsBeside] of each). [onLabelLongPress]: a hold on
/// the name does it (a hidden switch: nothing on screen says so).
class LabelledStepper extends StatelessWidget {
  const LabelledStepper({
    super.key,
    required this.label,
    required this.style,
    required this.stepper,
    this.caption,
    this.beside,
    this.onLabelLongPress,
  });

  final String label;

  /// A few words under the name saying what it is (a timer's), in the
  /// caption face and full ink.
  final String? caption;
  final TextStyle style;
  final ValueStepper stepper;
  final bool? beside;
  final VoidCallback? onLabelLongPress;

  /// Whether the name's longest word fits beside the stepper in [width].
  bool fitsBeside(BuildContext context, double width) => roomFor(
    context,
    width,
    label: label,
    style: style,
    stepperWidth: stepper.naturalWidth(context),
  );

  /// The same fit test for a list with a shared stepper width.
  static bool roomFor(
    BuildContext context,
    double width, {
    required String label,
    required TextStyle style,
    required double stepperWidth,
  }) {
    final longest = SetWords.widestOf(context, label.split(' '), style);
    return width - stepperWidth - Space.sm >= longest;
  }

  @override
  Widget build(BuildContext context) {
    final words = FitWords(label, style: style);
    final hold = onLabelLongPress;
    // The hold answers on the words alone, never the room between them and
    // the stepper (a thumb near the minus must not switch anything); the
    // words dim under the finger as a text action's do.
    final name = hold == null
        ? words
        : Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              container: true,
              onLongPress: hold,
              child: Pressable(
                builder: (context, press, child) => PressFade(
                  press: press,
                  to: context.skin.dimmed,
                  child: child,
                ),
                child: RawGestureDetector(
                  gestures: {
                    FingerTimedLongPress:
                        GestureRecognizerFactoryWithHandlers<
                          FingerTimedLongPress
                        >(
                          () =>
                              FingerTimedLongPress(duration: kLongPressTimeout),
                          (recognizer) => recognizer.onLongPress = hold,
                        ),
                  },
                  child: words,
                ),
              ),
            ),
          );
    final caption = this.caption;
    final named = caption == null
        ? name
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              name,
              FitWords(
                caption,
                style: context.skin.typography.caption.copyWith(
                  color: context.ground.text,
                ),
              ),
            ],
          );
    return LayoutBuilder(
      builder: (context, room) {
        final beside = this.beside ?? fitsBeside(context, room.maxWidth);
        if (beside) {
          return Row(
            spacing: Space.sm,
            children: [
              Expanded(child: named),
              stepper,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.xxs,
          children: [
            named,
            Align(alignment: AlignmentDirectional.centerEnd, child: stepper),
          ],
        );
      },
    );
  }
}

/// A stepper's sign: pressed from the frame a finger lands ([Pressable], by
/// paint alone), at the end of its range too (the value says why nothing
/// changed): the outline fills with a hairline; dressed up, the disc sinks
/// into its shadow. Held, it runs on ([ValueStepper.onRunning]).
class _Glyph extends StatefulWidget {
  const _Glyph({
    required this.icon,
    required this.label,
    this.onTap,
    this.onRunning,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onRunning;

  @override
  State<_Glyph> createState() => _GlyphState();
}

class _GlyphState extends State<_Glyph> {
  Timer? _run;

  void _start() {
    final step = widget.onTap;
    if (step == null) return;
    widget.onRunning?.call(true);
    step();
    // Each step is the one the value now allows; none: the range has ended.
    _run = Timer.periodic(Motion.again, (_) {
      final step = widget.onTap;
      step == null ? _stop() : step();
    });
  }

  void _stop() {
    if (_run == null) return;
    _run?.cancel();
    _run = null;
    widget.onRunning?.call(false);
  }

  @override
  void dispose() {
    // Gone under the finger: the run ends here too, told once the tree is
    // free to change.
    if (_run != null) {
      _run?.cancel();
      final ended = widget.onRunning;
      scheduleMicrotask(() => ended?.call(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onRunning == null) return _sign(context);
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        FingerTimedLongPress:
            GestureRecognizerFactoryWithHandlers<FingerTimedLongPress>(
              () => FingerTimedLongPress(duration: kLongPressTimeout),
              (hold) => hold
                ..onLongPress = _start
                ..onLongPressUp = _stop
                ..onLongPressCancel = _stop
                // Off the sign, as far as its press comes back up.
                ..onLongPressMoveUpdate = (move) {
                  if (move.offsetFromOrigin.distance > kTouchSlop) _stop();
                },
            ),
      },
      child: _sign(context),
    );
  }

  Widget _sign(BuildContext context) {
    final _Glyph(:icon, :label, :onTap) = widget;
    final skin = context.skin;
    final ground = context.ground;
    final on = onTap != null;
    final ink = on ? ground.text : ground.faintText;
    // Dressed up: a bone paper disc with the sign on it (a [PaperPiece]),
    // faded where the value is at its end; no ring.
    if (context.dress.isPaper) {
      return Semantics(
        button: true,
        enabled: on,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: SizedBox.square(
          dimension: ValueStepper.glyph,
          child: Pressable(
            contactEnabled: on,
            builder: (context, press, child) => PaperPiece(
              part: PaperPart.disc,
              id: label,
              press: press,
              enabled: on,
              child: child!,
            ),
            child: Material(
              type: MaterialType.transparency,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: onTap,
                customBorder: const CircleBorder(),
                highlightColor: Colors.transparent,
                focusColor: Colors.transparent,
                hoverColor: Colors.transparent,
                splashColor: Colors.transparent,
                child: Icon(
                  icon,
                  color: PaperPiece.inkOf(
                    context,
                    PaperPart.disc,
                    disabled: !on,
                  ),
                  size: ValueStepper.glyph * Sizes.glyphInDisc,
                ),
              ),
            ),
          ),
        ),
      );
    }
    BoxDecoration ring(Color? fill) => BoxDecoration(
      color: fill,
      shape: BoxShape.circle,
      border: Border.all(
        color: on ? ground.outline : ground.hairline,
        width: skin.shape.stroke,
      ),
    );
    return Semantics(
      button: true,
      enabled: on,
      label: label,
      excludeSemantics: true,
      child: Pressable(
        contactEnabled: on,
        builder: (context, press, child) => Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            highlightColor: Colors.transparent,
            child: SizedBox.square(
              dimension: ValueStepper.glyph,
              child: PressDecoration(
                press: press,
                rest: ring(null),
                down: ring(ground.hairline),
                child: child,
              ),
            ),
          ),
        ),
        child: Icon(
          icon,
          color: ink,
          size: ValueStepper.glyph * Sizes.glyphInDisc,
        ),
      ),
    );
  }
}
