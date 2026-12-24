import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/skin_type.dart';
import '../../domain/end_board_metrics.dart';

/// The order a screen reader goes through the end board: the banner, then
/// this phone's own line, though it lies under the board.
enum EndRead {
  banner,
  own,
  board,
  foot;

  /// [child] read in this place. Every part of the page says its own: one
  /// left out would be read before them all.
  Widget part(Widget child) => Semantics(
    container: true,
    explicitChildNodes: true,
    sortKey: OrdinalSortKey(index.toDouble()),
    child: child,
  );
}

/// The end board's words as this phone sets them: in its type, text size and
/// direction. Equal for the same three, so a plan keyed on it is made again
/// only when one of them changes.
@immutable
class EndWords {
  const EndWords(this.type, this.scaler, this.direction);

  factory EndWords.of(BuildContext context) => EndWords(
    context.skin.typography,
    MediaQuery.textScalerOf(context),
    Directionality.of(context),
  );

  final SkinType type;
  final TextScaler scaler;
  final TextDirection direction;

  /// How wide [text] is in [style], on one line.
  double width(TextStyle style, String text) {
    final p = _set(style, text);
    final w = p.width;
    p.dispose();
    return w;
  }

  /// How tall one line of [style] is.
  double line(TextStyle style) {
    final p = _set(style, 'Ag');
    final h = p.height;
    p.dispose();
    return h;
  }

  /// The least share [style] may be set at: its own size at the phone's
  /// text size 1 (the reading floor for the tag face), never larger.
  double least(TextStyle style) {
    final size = style.fontSize!;
    return size / scaler.scale(size);
  }

  /// How wide [text] is as the board sets each kind of its words.
  double measure(EndText kind, String text) => switch (kind) {
    EndText.role || EndText.word => width(type.tag, text),
    EndText.name || EndText.tag || EndText.slip => width(type.name, text),
  };

  TextPainter _set(TextStyle style, String text) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: direction,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  @override
  bool operator ==(Object other) =>
      other is EndWords &&
      other.type == type &&
      other.scaler == scaler &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(type, scaler, direction);
}
