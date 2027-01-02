import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../layout/set_words.dart';
import '../layout/space.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'paper_mark.dart';
import 'paper_piece.dart';
import 'primary_button.dart';

/// The words of a `PrimaryButton`: its label ([child]) and under it the
/// [detail] line where there is one, in the room its flags keep
/// (`PrimaryButton.roomForDetail`, `roomForMark`, `againNames`, `roomFor`).
class ButtonWords extends StatelessWidget {
  const ButtonWords({
    super.key,
    required this.detail,
    required this.size,
    required this.ink,
    required this.roomForDetail,
    required this.roomForMark,
    required this.roomForAgain,
    required this.roomFor,
    this.hangs = false,
    required this.child,
  });

  final String? detail;
  final ButtonSize size;
  final Color ink;
  final bool roomForDetail;
  final bool roomForMark;
  final bool roomForAgain;
  final String? roomFor;

  /// The label's check hangs beside it, and the label keeps its room clear at
  /// each side ([ButtonLabel.sideOf]).
  final bool hangs;
  final ButtonLabel child;

  /// The most lines a label takes.
  static const lines = 2;

  /// The check's size beside a label set in [style] on this phone: dressed
  /// up the done mark is the paper's own (wax and a brush tick), larger.
  static double markOf(BuildContext context, TextStyle style) {
    final scaled = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return context.dress.isPaper
        ? scaled * context.skin.parts.markScale
        : scaled;
  }

  /// The height of one line in [style] on this phone.
  static double _lineOf(BuildContext context, TextStyle style) =>
      SetWords.of(context, SpokenCopy.working, style).height;

  @override
  Widget build(BuildContext context) {
    final detail = this.detail;
    final type = context.skin.typography;
    final style = size.label(type);
    // Where nothing else keeps room for a second line (06), the two are set
    // close: at the regular size they are no taller than the button.
    final small = roomForAgain && !roomForDetail
        ? type.caption.copyWith(height: style.height)
        : type.caption;
    Widget shownAs(ButtonLabel child, [TextStyle? close]) => detail == null
        ? child
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              child,
              FitWords(
                detail,
                textAlign: TextAlign.center,
                // A long name that took two lines as the label takes two here.
                maxLines: roomForAgain ? lines : 1,
                style: (close ?? small).copyWith(color: ink),
              ),
            ],
          );
    final under =
        roomForDetail || roomForAgain || (roomFor != null && detail != null)
        ? _lineOf(context, small)
        : 0.0;
    final line = roomForDetail || roomForMark
        ? math.max(_lineOf(context, style), markOf(context, style))
        : 0.0;
    Widget keep(double height, [ButtonLabel? label]) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: shownAs(label ?? child),
      ),
    );
    if (roomFor case final words?) {
      return LayoutBuilder(
        builder: (context, room) {
          final side = hangs
              ? ButtonLabel.sideOf(context, words, style, room.maxWidth)
              : 0.0;
          final label = math.max(0.0, room.maxWidth - 2 * side);
          double tall(String words, TextStyle style, double width) =>
              FitWords.heightOf(
                context,
                words,
                style: style,
                textAlign: TextAlign.center,
                width: width,
                maxLines: lines,
              );
          // On 06 words that need two lines are set smaller, as little as fits
          // the button's own height: the cards laid out over it keep their
          // places as one is picked. "Try again" over two lines of names is
          // set close, all three in the button it was.
          final least = size.primaryHeight - 2 * Space.sm;
          if (roomForAgain &&
              !roomForDetail &&
              tall(words, style, label) > _lineOf(context, style) * 1.5) {
            for (final step in [type.action, type.tag]) {
              final firm = step.copyWith(height: style.height);
              if (tall(words, firm, label) > least) continue;
              final short = tall(words, small, label) < under * 1.5;
              if (detail == null || short) {
                return keep(
                  short ? _lineOf(context, style) + under : least,
                  child.text == words ? child.set(firm) : null,
                );
              }
              return SizedBox(
                height: least,
                child: OverflowBox(
                  maxHeight: size.primaryHeight,
                  child: shownAs(
                    child.set(type.tag.copyWith(height: 1)),
                    small.copyWith(height: 1),
                  ),
                ),
              );
            }
          }
          final asked = math.max(line, tall(words, style, label)) + under;
          final again = roomForAgain
              ? tall(BannerCopy.tryAgain, style, label) +
                    tall(words, small, room.maxWidth)
              : 0.0;
          return keep(math.max(asked, again));
        },
      );
    }
    return line == 0 ? shownAs(child) : keep(line + under);
  }
}

/// The label of a `PrimaryButton`, with the check before it once it is
/// [checked] (or its words end in `PrimaryButton.checkMark`): one form of
/// "Ready" done, everywhere.
class ButtonLabel extends StatelessWidget {
  const ButtonLabel(
    this.text, {
    super.key,
    required this.style,
    required this.checked,
    this.hangs,
    this.lands = false,
  });

  final String text;
  final TextStyle style;

  /// The same, in [smaller] type and the same ink.
  ButtonLabel set(TextStyle smaller) => ButtonLabel(
    text,
    style: smaller.copyWith(color: style.color),
    checked: checked,
    hangs: hangs,
    lands: lands,
  );
  final bool checked;

  /// On a button that stays down on this paper the words stand in the middle,
  /// check or none, and the check hangs left of them in the ink of the words.
  final DownShade? hangs;

  /// The check is pressed on now: whole in its first frame, it grows to its
  /// size over [Motion.quick].
  final bool lands;

  /// The largest a check hung beside the words is, whatever the text size.
  static const _mostHung = 28.0;

  /// The least it is made for [text] to stay on one line.
  static const _leastHung = 16.0;
  static const _landsFrom = 0.8;

  /// What a check hung beside [text] takes at its side, with the gap, and
  /// leaves free at the other, in [room]. It is no taller than its line, so it
  /// never leans on the count under it, and rather a little smaller than that
  /// [text] breaks in two for it.
  static double sideOf(
    BuildContext context,
    String text,
    TextStyle style,
    double room,
  ) {
    final hung = math.min(
      math.min(_mostHung, ButtonWords.markOf(context, style)),
      ButtonWords._lineOf(context, style),
    );
    final words = SetWords.of(
      context,
      text,
      DefaultTextStyle.of(context).style.merge(style),
    );
    final free = ((room - words.width) / 2).floorToDouble() - Space.xs;
    return (free < _leastHung ? hung : math.min(hung, free)) + Space.xs;
  }

  @override
  Widget build(BuildContext context) {
    final marked = text.endsWith(PrimaryButton.checkMark);
    final words = FitWords(
      marked
          ? text.substring(0, text.length - PrimaryButton.checkMark.length)
          : text,
      textAlign: TextAlign.center,
      maxLines: ButtonWords.lines,
      style: style,
    );
    final checked = this.checked || marked;
    final hangs = this.hangs;
    if (!checked && hangs == null) return words;
    if (hangs != null) {
      return LayoutBuilder(
        builder: (context, room) => _hung(
          context,
          words,
          checked,
          hangs,
          sideOf(context, text, style, room.maxWidth),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: Space.xs,
      children: [
        _check(context, ButtonWords.markOf(context, style), null),
        Flexible(child: words),
      ],
    );
  }

  Widget _check(BuildContext context, double size, DownShade? hangs) =>
      context.dress.isPaper
      ? PaperMark(
          size: size,
          color: hangs == null ? null : style.color,
          onColor: hangs?.fill,
        )
      : Icon(Icons.check, color: style.color, size: size);

  /// [words] with the check in the [side] left of them, once [checked].
  Widget _hung(
    BuildContext context,
    Widget words,
    bool checked,
    DownShade hangs,
    double side,
  ) {
    final size = side - Space.xs;
    final check = _check(context, size, hangs);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // As high as nothing, so the words stay where they are when it comes.
        SizedBox(
          width: side,
          height: 0,
          child: checked
              ? OverflowBox(
                  alignment: AlignmentDirectional.centerStart,
                  minWidth: 0,
                  maxWidth: size,
                  minHeight: 0,
                  maxHeight: size,
                  child: lands ? _landing(context, check) : check,
                )
              : null,
        ),
        Flexible(child: words),
        SizedBox(width: side),
      ],
    );
  }

  static Widget _landing(BuildContext context, Widget check) =>
      TweenAnimationBuilder(
        tween: Tween(begin: _landsFrom, end: 1.0),
        duration: Motion.within(context, Motion.quick),
        curve: Motion.land,
        builder: (context, scale, check) =>
            Transform.scale(scale: scale, child: check),
        child: check,
      );
}
