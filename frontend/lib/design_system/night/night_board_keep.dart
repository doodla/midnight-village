part of 'night_board.dart';

/// What a night board has for its player past its turn's window.
enum BoardKeep {
  nothing,

  /// Choose was pressed and its result has not come. The view of the window's
  /// close brings it, or shows that there is none (a pass).
  coming,

  /// A card is open.
  open,

  /// The finger that put the card away is still down.
  lifting,

  /// The player looks at their own card, by a tap or a hold: the board does
  /// not wait for it, the talk takes it over.
  looks,

  /// The same, and [coming].
  looksComing;

  /// A card is up, for the talk to take over.
  bool get shows => this == open || this == looks || this == looksComing;
}

/// What a [BoardLayout] is worked out from.
@immutable
class _LayoutKey {
  const _LayoutKey({
    required this.names,
    required this.room,
    required this.scale,
    required this.type,
    required this.tilt,
    required this.plate,
  });

  final List<String> names;
  final Size room;
  final double scale;
  final SkinType type;
  final double tilt;
  final double plate;

  @override
  bool operator ==(Object other) =>
      other is _LayoutKey &&
      other.plate == plate &&
      listEquals(other.names, names) &&
      other.room == room &&
      other.scale == scale &&
      identical(other.type, type) &&
      other.tilt == tilt;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(names), room, scale, tilt, plate);
}
