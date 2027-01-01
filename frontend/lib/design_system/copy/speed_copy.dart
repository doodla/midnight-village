part of 'copy.dart';

/// The speed run's two pages (`/speed`, `lib/features/speed/`): opened by its
/// address alone, by whoever measures a phone. No player meets them.
abstract final class SpeedCopy {
  static const title = Words._('Speed run');
  static const lede = Words._('Start, then put the phone down.');
  static const start = Words._('Start');

  static const smooth = Template('Smooth {n} of 100.');
  static const worst = Template(
    'Worst: {moment}, {n} of 100, longest pause {seconds} s.',
  );

  /// In place of the score, where there is none to set beside another.
  static const animationsOff = Words._("This phone's animations are off.");
  static const notEvery = Words._('Not every moment was measured.');

  /// In the table, for a moment without pictures.
  static const notMeasured = Words._('not measured');

  static const covers = Words._('Four moments only, not the whole game.');

  /// What was new to the phone as the run began.
  static const gameNew = Words._('First run. The game was new here.');
  static const gameKept = Words._('First run. The phone had the game.');
  static const firstRun = Words._('First run.');
  static const notFirst = Template('Run {n} since this page opened.');
  static const pictures = Template('{n} pictures were ready before the deal.');

  /// The two rounds of one run: everything new, then the same game
  /// with its pictures and effects known.
  static const first = Words._('First');
  static const second = Words._('Second');

  static const deal = Words._('the deal');
  static const card = Words._('the card');
  static const nightfall = Words._('nightfall');
  static const dawn = Words._('the dawn');

  static const tooClose = Template('Within {n} points: too close to call.');

  static const copyResult = Words._('Copy result');
  static const again = Words._('Run again');

  /// It broke off.
  static const hidden = Words._('The page was put away.');
  static const turned = Words._('The phone was turned.');
  static const touched = Words._('The screen was touched.');
  static const stuck = Words._('The run stopped early.');
  static const stoppedAt = Template('It stopped at {moment}.');
  static const notLoaded = Words._('The game did not load.');
}
