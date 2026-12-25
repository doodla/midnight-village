import 'dart:math' as math;
import 'dart:ui';

import '../skin/art_set.dart';
import 'board_places.dart';

/// The hour on the village board. It alone says how the board is lit, where
/// the moon stands and how brightly the lantern burns: the wolf's shadow is on
/// the cloth every night, whoever is a Werewolf and whatever happened.
enum BoardHour {
  dusk(moon: -0.054, glow: 1),
  night(moon: 0.54, glow: 0.45),

  /// Not painted yet: the board keeps the light it has ([painted]).
  day(moon: 1.1, glow: 0),
  sunset(moon: 1.1, glow: 1);

  const BoardHour({required this.moon, required this.glow});

  /// How far the moon is along its way over the roofs, 0 where it comes up
  /// and 1 where it sets; outside that it is behind them.
  final double moon;

  /// How strongly the lantern lights the cloth.
  final double glow;

  bool get painted => this == dusk || this == night;

  /// The hour that comes after this one.
  BoardHour get next => values[(index + 1) % values.length];

  /// The painted board, and the strip of roofs that stands before the moon.
  ArtImage plate(ArtSet art, BoardShape shape) => ArtImage(
    '${art.folder}/board/${name}_${shape.file}.webp',
    pixels: shape.size * 2,
  );

  ArtImage roofs(ArtSet art, BoardShape shape) => ArtImage(
    '${art.folder}/board/roofs_${name}_${shape.file}.webp',
    pixels: Size(shape.size.width, shape.roofs) * 2,
  );

  /// The middle of the moon [way] along its path over [places]. Where it stands
  /// beside the title at night the path is a longer one, and sets beyond the
  /// screen's edge.
  static Offset moonAt(BoardPlaces places, double way) {
    final up = places.moonAtNight;
    final base = places.sky + 4;
    if (places.moonBeside) {
      final on = (way - dusk.moon) / (night.moon - dusk.moon);
      return Offset(
        lerpDouble(places.size.width * 0.1, up.dx, on)!,
        base - math.sin(on * math.pi / 2) * (base - up.dy),
      );
    }
    final angle = math.pi * (1 - way);
    return Offset(
      places.size.width / 2 + math.cos(angle) * places.size.width * 0.4,
      base - math.sin(angle) * (base - up.dy),
    );
  }
}
