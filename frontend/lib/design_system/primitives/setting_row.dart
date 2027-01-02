import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'paper_mark.dart';
import 'paper_piece.dart';

/// One setting on a sheet of paper: its name at the left, what it is set to at
/// the right ([control], a [PaperSwitch] or a [SlipWord]). The whole row is the
/// target, [heightOf] high, and the control sinks under the finger.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.label,
    required this.onTap,
    required this.control,
    this.on,
    this.spoken,
  });

  final String label;
  final VoidCallback onTap;
  final Widget Function(Animation<double> press) control;

  /// On or off, for a screen reader; null where the row is no switch.
  final bool? on;

  /// Said after the label where the control has a word of its own.
  final String? spoken;

  static const _low = Sizes.finger + Space.hairline;
  static const _high = Sizes.finger + Space.smPlus;

  /// From this height a phone has room for the higher row.
  static const _tall = 660.0;

  /// Every row's height on this phone: a finger's, or the words' own at a
  /// large text size.
  static double heightOf(BuildContext context) {
    final style = context.skin.typography.buttonLabel;
    final words = MediaQuery.textScalerOf(
      context,
    ).scale(style.fontSize! * (style.height ?? 1.2));
    final row = MediaQuery.sizeOf(context).height < _tall ? _low : _high;
    return words + Space.sm > row ? words + Space.sm : row;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: label,
    value: spoken,
    toggled: on,
    button: on == null,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      builder: (context, press, words) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: heightOf(context),
          child: Row(
            spacing: Space.md,
            children: [
              Expanded(child: words!),
              control(press),
            ],
          ),
        ),
      ),
      child: FitLine(
        label,
        alignment: AlignmentDirectional.centerStart,
        style: context.skin.typography.buttonLabel.copyWith(
          color: context.ground.text,
        ),
      ),
    ),
  );
}

/// A switch cut from paper: a slot with a light disc in it. On, the slot is
/// navy and the disc is at the right and wears the one tick; off, the slot is
/// pale and the disc is at the left and bare: never said by colour alone.
class PaperSwitch extends StatelessWidget {
  const PaperSwitch({super.key, required this.on, this.press});

  final bool on;
  final Animation<double>? press;

  static const size = Size(56, 28);
  static const _disc = 22.0;

  @override
  Widget build(BuildContext context) {
    final night = context.skin.night;
    return SizedBox.fromSize(
      size: size,
      child: _Slip(
        id: #paperSwitch,
        fill: on ? null : night.faintText,
        press: press,
        child: AnimatedAlign(
          duration: Motion.within(context, Motion.quick),
          curve: Motion.curve,
          alignment: on ? Alignment.centerRight : Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.xxs),
            child: on
                ? PaperMark(
                    size: _disc,
                    color: night.text,
                    onColor: night.panel,
                  )
                : SizedBox.square(
                    dimension: _disc,
                    child: context.dress.isPaper
                        ? PaperPiece(
                            part: PaperPart.disc,
                            id: #paperSwitchOff,
                            fill: night.text,
                            child: const SizedBox.expand(),
                          )
                        : DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: const CircleBorder(),
                              color: night.text,
                            ),
                          ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A word on a slip of navy paper at the end of a [SettingRow] ("Get"): what a
/// tap on the row does.
class SlipWord extends StatelessWidget {
  const SlipWord(this.word, {super.key, this.press});

  final String word;
  final Animation<double>? press;

  @override
  Widget build(BuildContext context) => _Slip(
    id: word,
    press: press,
    child: ConstrainedBox(
      constraints: BoxConstraints(minWidth: PaperSwitch.size.width),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.xs,
        ),
        child: Text(
          word,
          textAlign: TextAlign.center,
          style: context.skin.typography.buttonLabelSmall.copyWith(
            color: context.dress.isPaper
                ? PaperPiece.inkOf(context, PaperPart.nameTag)
                : context.skin.night.text,
          ),
        ),
      ),
    ),
  );
}

/// What a control is cut from: navy paper, or a plain navy pill.
class _Slip extends StatelessWidget {
  const _Slip({required this.id, required this.child, this.press, this.fill});

  final Object id;

  /// Null: navy.
  final Color? fill;
  final Widget child;
  final Animation<double>? press;

  @override
  Widget build(BuildContext context) => context.dress.isPaper
      ? PaperPiece(
          part: PaperPart.nameTag,
          id: id,
          level: true,
          fill: fill,
          press: press,
          child: child,
        )
      : DecoratedBox(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: fill ?? context.skin.night.panel,
          ),
          child: child,
        );
}
