import 'package:flutter/widgets.dart';

import '../skin/art_set.dart';

/// Whether 08, 09 and the end are drawn as the stand-in board: a build made to be
/// measured beside today's (`--dart-define=BOARD_STANDIN=true`), never merged.
const boardStandin = bool.fromEnvironment('BOARD_STANDIN');

/// What the one board is told to be.
enum StandinPhase { night, talk, vote, end }

/// The stand-in's pictures (`assets/standin/`).
abstract final class StandinArt {
  static const night = ArtImage(
    'assets/standin/board-night.webp',
    pixels: Size(720, 1603),
  );
  static const board = ArtImage(
    'assets/standin/board.webp',
    pixels: Size(720, 1603),
  );
  static const end = ArtImage(
    'assets/standin/board-end.webp',
    pixels: Size(720, 1603),
  );
  static const sample = 'assets/standin/sample.json';

  /// The sample's clock: longer than anyone measures for.
  static const sampleClock = Duration(minutes: 5);
  static const hank = ArtImage(
    'assets/standin/hank.webp',
    pixels: Size(172, 663),
  );
  static const rope = ArtImage(
    'assets/standin/rope.webp',
    pixels: Size(976, 46),
  );

  /// Every sigil cut round, then the hourglass and the check, [across] to a
  /// row.
  static const signs = ArtImage(
    'assets/standin/signs.webp',
    pixels: Size(1344, 896),
  );
  static const across = 6;
  static const cell = 224.0;
  static const disc = 192.0;

  /// How the sheet's marks and slips sit, as shares of what they are on.
  static const left = 0.165;
  static const right = 1 - left;
  static const noOneDown = 0.33;
  static const ropeLeaves = 0.8;
  static const checkIn = 0.05;
  static const loopEndAcross = 0.8;
  static const loopEndDown = 0.6;

  /// From this phone's own sign to the cloth's foot.
  static const ownClear = 10.0;
  static const ownClearSmall = 2.0;

  static const shade = Offset(0, 3);
  static const cardRound = Radius.circular(5);

  static const hourglass = 19;
  static const check = hourglass + 1;

  /// Where cell [index] is in [signs], as shares of the sheet.
  static Rect cellOf(int index) => Rect.fromLTWH(
    index % across / across,
    index ~/ across * cell / signs.pixels.height,
    1 / across,
    cell / signs.pixels.height,
  );
}
