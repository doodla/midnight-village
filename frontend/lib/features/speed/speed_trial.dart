import 'dart:convert';

import '../../core/perf/perf_env.dart';
import '../../core/update/build_id.dart';
import '../../design_system/copy/copy.dart';
import 'page_stub.dart' if (dart.library.js_interop) 'page_web.dart' as browser;
import 'speed_result.dart';
import 'speed_script.dart';

/// What outlives a page's loads, and loading it again.
class TrialPage {
  const TrialPage();

  String? kept(String name, {bool phone = false}) =>
      browser.kept(name, phone: phone);
  void keep(String name, String? text, {bool phone = false}) =>
      browser.keep(name, text, phone: phone);
  void loadAgain() => browser.loadAgain();
}

/// One game of the trial, as it is kept and copied.
class TrialGame {
  TrialGame(this.json);

  final Map<String, Object?> json;

  bool get changed => json['kind'] == SpeedTrial._changed;

  /// The ms of each effect made ready before the table stood.
  List<double> get pieces => [
    for (final ms in json['pieces_ms'] as List? ?? const [])
      (ms as num).toDouble(),
  ];

  /// The number [column] of [moment]; null where it has none.
  int? of(Moment moment, String column) {
    final row = (json['moments']! as Map)[moment.name] as List?;
    return row?[SpeedResult.columns.indexOf(column)] as int?;
  }
}

/// `/speed?trial=1`: four short games (the first four moments once), as the app
/// is today and with two changes, the page loaded again before each. What is
/// played lives in the tab between two loads.
///
/// The copied text:
/// - `games`, in the order played, each with its `place` and its `kind`.
///   `today`: the app as players have it. `new`: the small picture is drawn to
///   its end before the table stands (`drawEffects`), and the board casts
///   the stepped paper shadow (`steppedBoardShadows`). Of two trials begun one
///   after the other, the second is the other way round.
/// - `moments`: in the order of `columns` (`SpeedResult.toJson`).
///   `longest_gap_ms` is the worst picture.
/// - `waited_ms`: how long the page rested before the table stood, the same for
///   both kinds (`SpeedRun.restsFor`), so that a better deal is not the rest's.
///   The small picture is drawn inside it; more than that is what it took.
/// - `pieces_ms`: each effect of the small picture, in order. The longest is the
///   most a tap would have waited, before its own screen is drawn. No real tap is
///   made: the table's only one opens 03, whose effects the deal would then have.
/// - The `new` deal and card turn show the small picture, the `new` dawn the
///   shadow. Not wholly: in the lab 2 of the dawn's 25 effects, and 1 of
///   nightfall's 3, were among those the small picture had built.
///   And the deal still builds 1 of its own on a screen of 2.625, 3 at 320 x 568.
/// - Chrome keeps built effects in memory and on the disk, by their text, so a
///   later game may find them ready. Set the first game beside the fourth, which
///   is of the same kind: where the fourth is much faster, only the first tells
///   of a phone new to the game, and the next trial begins with the other kind.
/// - On the JavaScript build (`?renderer=js`) `new` is no fair test of the small
///   picture: its effects are built on another surface than the screen's.
class SpeedTrial {
  SpeedTrial({this.page = const TrialPage()}) {
    final text = page.kept(_key);
    if (text == null) return;
    try {
      final kept = jsonDecode(text) as Map<String, Object?>;
      if (kept['commit'] != BuildId.mine) {
        end();
        return;
      }
      _first = kept['first']! as String;
      _facts = (kept['facts'] as Map?)?.cast();
      games.addAll([
        for (final game in kept['games']! as List)
          TrialGame((game as Map).cast<String, Object?>()),
      ]);
      on = due = kept['due']! as bool;
    } catch (_) {
      end();
      return;
    }
    brokenOff = !due && !over;
    if (brokenOff) end();
  }

  static const _key = 'speed-trial';
  static const _firstKey = 'speed-trial-first';
  static const _today = 'today', _changed = 'new';
  static const count = 4;

  /// Of what a trial plays and tells; its measuring is [SpeedResult.version].
  static const version = 1;

  final TrialPage page;
  final games = <TrialGame>[];
  var _first = _today;
  Map<String, Object?>? _facts;

  /// A game is to be played now: the page was loaded again for it.
  var due = false;

  /// A game is being played, or is due.
  var on = false;

  /// The page is being loaded again: nothing more starts in this one.
  var leaving = false;

  /// The page was opened again in the middle of a game.
  var brokenOff = false;

  bool get over => games.length == count;

  /// Which game is on, or next.
  int get place => games.length + 1;

  /// The first and the last are of one kind, the two between of the other.
  bool get changed =>
      (_first == _changed) == (games.isEmpty || games.length == count - 1);

  /// From Start: forgets the last trial, and loads the page for the first game.
  void begin() {
    games.clear();
    _facts = null;
    _first = page.kept(_firstKey, phone: true) == _today ? _changed : _today;
    page.keep(_firstKey, _first, phone: true);
    _next();
  }

  /// The game begins: a page opened again from here on finds it broken off.
  void play() {
    due = false;
    _keep();
  }

  /// The game is played; the page is loaded for the next, or this was the last.
  void played(
    SpeedRound round, {
    required double period,
    required double waited,
    required List<double> pieces,
    required Map<String, Object?> visit,
    required bool reducedMotion,
    required double textScale,
  }) {
    _facts = SpeedResult.facts(
      phone: perfEnvironment(),
      period: period,
      reducedMotion: reducedMotion,
      textScale: textScale,
    );
    games.add(
      TrialGame({
        'place': place,
        'kind': changed ? _changed : _today,
        'screen_hz': (1000 / period).round(),
        'visit': visit,
        'touched': round.touched.contains(true),
        'pictures_ready_before_deal': round.picturesReady,
        'waited_ms': waited.round(),
        if (pieces.isNotEmpty)
          'pieces_ms': [for (final ms in pieces) (ms * 10).round() / 10],
        'moments': {
          for (final MapEntry(:key, :value) in round.moments.entries)
            key.name: SpeedResult.count(value, period),
        },
        if (round.restless.isNotEmpty)
          'never_still': [for (final moment in round.restless) moment.name],
        if (round.missed.isNotEmpty) 'not_recorded': {...round.missed}.toList(),
      }),
    );
    over ? _keep() : _next();
  }

  void end() {
    due = on = false;
    games.clear();
    forget();
  }

  /// The tab keeps the trial no more; this page still shows it.
  void forget() => page.keep(_key, null);

  bool get reducedMotion => _facts?['reduced_motion'] == true;

  Map<String, Object?> toJson() => {
    ...?_facts,
    'trial': version,
    'columns': SpeedResult.columns,
    'games': [for (final game in games) game.json],
    'notes': 'frontend/lib/features/speed/speed_trial.dart',
  };

  void _next() {
    due = on = true;
    _keep();
    leaving = true;
    page.loadAgain();
  }

  void _keep() {
    final text = jsonEncode({
      'first': _first,
      'due': due,
      'commit': BuildId.mine,
      'facts': _facts,
      'games': [for (final game in games) game.json],
    });
    page.keep(_key, text);
    if (page.kept(_key) != text) throw const SpeedHalt(SpeedCopy.noKeeping);
  }
}
