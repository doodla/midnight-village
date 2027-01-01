import 'package:flutter/painting.dart';

/// The board's words: a role of the skin's scale at a size the board measured
/// for its papers. The face and the weight stay the role's own.
extension BoardType on TextStyle {
  TextStyle sized(
    double size, {
    Color? color,
    double? height,
    double? letterSpacing,
  }) => copyWith(
    fontSize: size,
    color: color,
    height: height,
    letterSpacing: letterSpacing,
  );
}
