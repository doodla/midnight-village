/// [pieces] as a screen reader says them one after the other, a pause between:
/// a full stop after a piece with no closing mark of its own, none after the
/// last.
String spokenInTurn(Iterable<String> pieces) {
  final said = StringBuffer();
  String? before;
  for (final piece in pieces) {
    if (before != null) said.write(_closed.hasMatch(before) ? ' ' : '. ');
    said.write(piece);
    before = piece;
  }
  return '$said';
}

final _closed = RegExp(r'[.!?…]$');
