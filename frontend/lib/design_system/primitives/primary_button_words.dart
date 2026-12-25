import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../skin/dress.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'primary_button_kinds.dart';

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
    required this.child,
  });

  final String? detail;
  final ButtonSize size;
  final Color ink;
  final bool roomForDetail;
  final bool roomForMark;
  final bool roomForAgain;
  final String? roomFor;
  final Widget child;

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
  static double _lineOf(BuildContext context, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: SpokenCopy.working, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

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
    final shown = detail == null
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
                style: small.copyWith(color: ink),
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
    Widget keep(double height) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Align(widthFactor: 1, heightFactor: 1, child: shown),
    );
    if (roomFor case final words?) {
      return LayoutBuilder(
        builder: (context, room) {
          double tall(String words, TextStyle style) => FitWords.heightOf(
            context,
            words,
            style: style,
            width: room.maxWidth,
            maxLines: lines,
          );
          final asked = math.max(line, tall(words, style)) + under;
          final again = roomForAgain
              ? tall(BannerCopy.tryAgain, style) + tall(words, small)
              : 0.0;
          return keep(math.max(asked, again));
        },
      );
    }
    return line == 0 ? shown : keep(line + under);
  }
}
