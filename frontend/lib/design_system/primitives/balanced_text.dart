import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../layout/set_words.dart';
import 'fit_line.dart';

/// A paragraph that never ends on one word alone (a widow): set at the full
/// width, and only when its last line would hold a single word, as narrow
/// as it can be in the same number of lines (CSS's `text-wrap: balance`),
/// which brings a word or two down to keep it company.
class BalancedText extends StatelessWidget {
  const BalancedText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final span = TextSpan(text: text, style: style);
        final room = constraints.maxWidth;
        final width = constraints.hasBoundedWidth
            ? SetWords(
                span,
                scaler: scaler,
                direction: Directionality.of(context),
              ).ask((
                #balanced,
                room,
              ), (painter) => FitWords.widowFreeWidth(painter, room))
            : null;
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            // A hair over the measured width: the paragraph lays out as
            // measured, whatever the rounding.
            width: width == null
                ? null
                : math.min(constraints.maxWidth, width + 0.5),
            child: Text.rich(span),
          ),
        );
      },
    );
  }
}
