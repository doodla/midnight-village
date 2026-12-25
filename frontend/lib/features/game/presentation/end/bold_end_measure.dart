import 'package:flutter/widgets.dart';

import '../../../../design_system/board/board_type.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_bold_votes.dart';
import '../../domain/end_bold_words.dart';

/// The end's words on the painted board: how each kind is set, and the only
/// place where any of them is measured. A text is measured once, large: its
/// width goes with its size.
class BoldEndType {
  BoldEndType(this.skin);

  final Skin skin;
  final _wide = <(BoldFace, String), double>{};

  /// The names, for `placeBoldVotes`.
  late final names = BoldNames((text, size) => wide(BoldFace.name, text, size));

  static const _at = 100.0;

  /// [face] at [size]; the reader's text size is in it already.
  TextStyle style(
    BoldFace face,
    double size, {
    Color? color,
    double height = 1,
  }) {
    final type = skin.typography;
    return switch (face) {
      BoldFace.name => type.nameSmall,
      BoldFace.role => type.tag,
      BoldFace.foot => type.body,
      BoldFace.strong => type.buttonLabelLarge,
    }.sized(size, color: color, height: height);
  }

  double wide(BoldFace face, String text, double size) =>
      (_wide[(face, text)] ??= _measured(style(face, _at), text)) * size / _at;

  static double _measured(TextStyle style, String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// Lines the plan parted, set as it measured them.
class BoldLines extends StatelessWidget {
  const BoldLines(
    this.lines, {
    super.key,
    required this.style,
    this.align = TextAlign.center,
  });

  final List<String> lines;
  final TextStyle style;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => Text(
    lines.join('\n'),
    style: style,
    textAlign: align,
    softWrap: false,
    overflow: TextOverflow.visible,
    textScaler: TextScaler.noScaling,
  );
}
