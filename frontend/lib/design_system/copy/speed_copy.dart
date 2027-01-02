part of 'copy.dart';

/// The speed run's two pages (`/speed`, `lib/features/speed/`): opened by its
/// address alone, by whoever measures a phone. No player meets them.
abstract final class SpeedCopy {
  static const title = Words._('Speed run');
  static const lede = Words._('Start, then put the phone down.');
  static const start = Words._('Start');

  static const smooth = Template('Smooth {n} of 100.');

  /// Beside every score: two are only comparable with the same number here.
  static const test = Template('Test {n}.');
  static const firstFour = Template('First four: {n} of 100.');
  static const worst = Template(
    'Worst: {moment}, {n} of 100, longest pause {seconds} s.',
  );

  /// In place of the score, where there is none to set beside another.
  static const animationsOff = Words._("This phone's animations are off.");
  static const notEvery = Words._('Not every moment was measured.');

  /// In the table, for a moment without pictures.
  static const notMeasured = Words._('–');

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
  static const scroll = Words._('the fast scroll');
  static const drag = Words._('the slow scroll');
  static const choice = Words._('the choice');
  static const vote = Words._('the vote');
  static const change = Words._('the new vote');
  static const reveal = Words._('the reveal');
  static const board = Words._('the end board');

  /// Of two results: the scores of the first four, and one of those moments in
  /// both.
  static const tooClose = Template('First four within {n}: too close to call.');
  static const momentTooClose = Template('One of those four: within {n}.');

  static const copyResult = Words._('Copy result');
  static const again = Words._('Run again');

  /// It broke off, or was [touched] and played on.
  static const hidden = Words._('The page was put away.');
  static const turned = Words._('The phone was turned.');
  static const touched = Words._('The screen was touched.');
  static const stuck = Words._('The run stopped early.');
  static const stoppedAt = Template('It stopped at {moment}.');
  static const notLoaded = Words._('The game did not load.');

  /// `/speed?trial=1`: short games, as today and with a change in turn, the page
  /// loaded again before each.
  static const trialTitle = Words._('Speed trial');
  static const trialLede = Template(
    '{n} short games, about two minutes. The page reloads between them. '
    'Start, then put the phone down.',
  );
  static const game = Template('Game {n} of {all}');

  /// As [test]: two trials are only comparable with the same numbers here.
  static const trialTest = Template('Test {n}, trial {trial}.');
  static const trialDone = Words._('All games played.');
  static const brokenOff = Words._('The trial was broken off.');
  static const noKeeping = Words._('This browser forgets between games.');

  static const plain = Words._('today');
  static const changed = Words._('new');
  static const kindOf = Template('{n} {kind}');
  static const readCells = Words._(
    'Longest pause in ms, late pictures of all.',
  );
  static const late = Template('{ms} ms\n{late} of {pictures}');
  static const pieces = Template(
    'Getting ready, game {n}. Longest step {longest} ms, usual {middle} ms.',
  );
}
