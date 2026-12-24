import 'package:midnight_village/design_system/primitives/torn_paper.dart';

/// Runs [walk], which paints the screen onto a canvas of its own to read the
/// calls, with torn paper drawn call by call: a kept piece (`TornPaper`) is
/// one picture there, and its strokes and colours go unseen. What the screen
/// keeps is left as it was.
T drawnStraight<T>(T Function() walk) {
  final keeps = TornPaper.keeps;
  TornPaper.keeps = false;
  try {
    return walk();
  } finally {
    TornPaper.keeps = keeps;
  }
}
