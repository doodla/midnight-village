import 'dart:ui';

import 'board_shape.dart';

/// The place of the title's paper: as high for any title.
class BoardTitlePlace {
  BoardTitlePlace(Size size, {double textScale = 1, this.inset = 0})
    : big = BoardShape.tallOn(size),
      scale = textScale.clamp(1.0, most);

  /// The most it grows with the reader's text size.
  static const most = 1.3;

  /// The number in the title against its words.
  static const figure = 1.32;

  final bool big;

  /// What the phone keeps for itself at the top.
  final double inset;

  /// How much it has grown with the reader's text size.
  final double scale;

  /// Its letters' size at the plain text size, and how far under [inset] it
  /// hangs. A short phone's is smaller: at 24 it would hang over the houses.
  double get size => big ? 24 : 20;
  double get top => big ? 10 : 6;

  double get height => _height(scale);
  double get foot => inset + top + height;

  /// [foot] at the largest text.
  double get lowest => inset + top + _height(most);

  double _height(double scale) => size * scale * figure + (big ? 20 : 10);
}
