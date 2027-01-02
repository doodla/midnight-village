import 'dart:convert';

import 'field_pacing.dart';
import 'field_recorder.dart';
import 'perf.dart';
import 'perf_records.dart';

/// The quiet recorder's summary of a game's end (or of the play before the
/// tab was hidden): what `field_beacon.dart` sends to the server
/// (`POST /api/observe/summary/`; `backend/apps/observe/summary.py` keeps
/// only this shape, and only the words of its closed lists). Kinds of tap,
/// screens, paths without ids, times and counts, and a few coarse facts of
/// the phone (the browser's name for itself reduced to
/// only "android chrome" and the like): never a name, a role, a card, a
/// vote, a code or an id.
///
/// Per kind of tap and per leg it holds up to [mostValues] of its values,
/// spread over their range (the smallest, the largest and evenly between),
/// so the server can merge summaries into a median and a 90th percentile
/// without every tap. A tap that started nothing is counted (`idle`), not
/// timed; a screen change with no cause within `cause_within_ms` is
/// `(none)`, counted, not timed.
///
/// `pace` holds, per screen and per declared change of screen, the gaps
/// between pictures while something moved ([FieldPacing]).
const fieldSummaryVersion = 1;
const mostEntries = 16;
const mostValues = 16;

/// What a summary may weigh, as sent (the server refuses over 8 KB).
const mostSummaryBytes = 7000;

/// A request counts as a cold start when the time outside the server's own
/// count (the round trip less `Server-Timing`'s `total`: the network, the
/// platform and a server instance starting) is this far above the game's
/// usual (`boot`), or its database connection is (`db_wake`: Neon waking).
const coldBootOver = 700.0;
const coldConnectOver = 250.0;

/// Return a bounded report of completed taps, requests, outcomes and what
/// broke.
/// [environment] stands in for the recorder's own (the quiet mode reads it
/// only when a first summary is made, never at the app's start).
String? fieldSummaryJson(
  FieldRecorder r, {
  required String commit,
  required String end,
  Map<String, Object?>? environment,
}) {
  r.settleRest();
  for (final (values, entries) in [
    (mostValues, mostEntries),
    (8, mostEntries),
    (4, 8),
    (2, 4), // Many tap kinds, failures and cold starts in the same game.
  ]) {
    final summary = fieldSummary(
      r,
      commit: commit,
      end: end,
      values: values,
      entries: entries,
      environment: environment,
    );
    if (summary == null) return null;
    final text = jsonEncode(summary);
    if (text.length <= mostSummaryBytes &&
        utf8.encode(text).length <= mostSummaryBytes) {
      return text;
    }
  }
  return null;
}

Map<String, Object?>? fieldSummary(
  FieldRecorder r, {
  required String commit,
  required String end,
  int values = mostValues,
  int entries = mostEntries,
  Map<String, Object?>? environment,
}) {
  final done = r.taps.where((t) => t.done).toList();
  final asked = r.requests.where((q) => q.doneAt != null).toList();
  final drops = droppedSockets(r);
  if (done.isEmpty &&
      asked.isEmpty &&
      !r.hasTapCounts &&
      drops == 0 &&
      r.errors.byScreen.isEmpty) {
    return null;
  }

  Map<String, Object?> legs(int n, Map<String, Iterable<double?>> named) => {
    'n': n,
    for (final MapEntry(key: name, value: of) in named.entries)
      if (spreadOf(of, values) case final v when v.isNotEmpty) name: v,
  };

  final byTap = _grouped(done, (t) => t.kind);
  final byScreen = r.frames.entries.where((e) => e.value.frames > 0).toList()
    ..sort((a, b) => b.value.frames.compareTo(a.value.frames));
  final byChange = _grouped(
    r.screens,
    (s) => '${s.from} > ${s.to} (${s.cause})',
  );
  final env = environment ?? r.environment;
  final failed = asked.where((q) => q.unanswered || q.serverFailed);
  final lost = r.lostTaps;
  return {
    'v': fieldSummaryVersion,
    'cause_within_ms': FieldRecorder.busyFor.round(),
    'commit': commit,
    'end': end,
    'env': {
      if (env['agent'] case final String agent) 'agent': coarseAgent(agent),
      for (final key in const [
        'pixel_ratio',
        'renderer',
        'isolated',
        'fallback',
        'cores',
        'memory_gb',
        'main_bundle_ms',
        'engine_ms',
      ])
        key: ?env[key],
      if (r.firstFrameAt case final first?) 'first_frame_ms': first.round(),
    },
    'taps': {
      for (final (kind, taps) in _keepVotes(byTap, entries, (group) {
        final tap = group.$2.first;
        return tap.screen == 'vote' &&
            !tap.hold &&
            (tap.control == 'main_button' || tap.control == 'vote_slip');
      }))
        kind: {
          ...legs(taps.length, {
            'heard': taps.map((t) => t.heard),
            'screen': taps.map((t) => t.toScreen),
            'left': taps.map((t) => t.toLeft),
            'answer': taps.map((t) => t.roundTrip),
            'applied': taps.map((t) => t.toApplied),
            'shown': taps.map((t) => t.toShown),
            'total': taps.map((t) => t.total),
          }),
          if (taps.where((t) => t.idle).length case final idle when idle > 0)
            'idle': idle,
        },
    },
    'frames': {
      for (final MapEntry(key: screen, value: f) in _keepVotes(
        byScreen,
        entries,
        (e) => e.key == 'vote',
      ))
        screen: {
          'frames': f.frames,
          'over_50': f.over50,
          'over_100': f.over100,
          'worst': _r(f.worst),
          if (median(f.totals) case final m?) 'median': _r(m),
        },
    },
    if (_pace(r.pacing, entries) case final pace when pace.isNotEmpty)
      'pace': pace,
    'screens': {
      for (final (change, list) in _keepVotes(byChange, entries, (group) {
        final change = group.$2.first;
        return change.from == 'vote' || change.to == 'vote';
      }))
        change: list.first.cause == 'none'
            ? {'n': list.length}
            : legs(list.length, {
                'first': list.map((s) => s.toFirstFrame),
                'content': list.map((s) => s.toContent),
              }),
    },
    'requests': {
      for (final (path, list) in _grouped(
        asked,
        (q) => '${q.method} ${q.path}',
      ).take(entries))
        path: legs(list.length, {
          'round': list.map((q) => q.roundTrip),
          'server': list.map((q) => q.serverTotal),
          'connect': list.map((q) => q.serverConnect),
          'outside': list.map(_outside),
          'setup': list.map((q) => q.setup),
          'before': list.map((q) => q.before),
          'wait': list.map((q) => q.wait),
        }),
    },
    // Apart from `requests`, which keeps only the commonest paths.
    if (failed.isNotEmpty)
      'failed': {
        for (final (path, list) in _grouped(
          failed,
          (q) => '${q.method} ${q.path}',
        ).take(entries))
          path: {
            if (list.where((q) => q.unanswered).length case final n when n > 0)
              'no_answer': n,
            if (list.where((q) => q.serverFailed).length case final n
                when n > 0)
              'server_error': n,
          },
      },
    if (r.errors.byScreen.isNotEmpty)
      'errors': {
        for (final MapEntry(key: screen, value: kinds)
            in _most<Map<String, int>>(
              r.errors.byScreen,
              entries,
              (kinds) => kinds.values.fold(0, (sum, n) => sum + n),
            ))
          screen: Map.fromEntries(_most<int>(kinds, entries, (n) => n)),
      },
    if (lost.lost.isNotEmpty || lost.landed.isNotEmpty)
      'lost_taps': {
        for (final kind in PlayerTap.values)
          if (lost.lost[kind] != null || lost.landed[kind] != null)
            kind.name: {'lost': ?lost.lost[kind], 'landed': ?lost.landed[kind]},
      },
    if (r.voteRoutes.isNotEmpty) 'vote_transport': {...r.voteRoutes},
    'cold': coldStarts(asked),
    'socket': {
      'events': r.sockets.where((s) => !s.state).length,
      'opened': r.sockets.where((s) => s.what == 'connected').length,
      'dropped': drops,
    },
  };
}

/// The [entries] of [all] that [count] the most, the most first.
Iterable<MapEntry<String, T>> _most<T>(
  Map<String, T> all,
  int entries,
  int Function(T) count,
) =>
    (all.entries.toList()
          ..sort((a, b) => count(b.value).compareTo(count(a.value))))
        .take(entries);

Map<String, Object?> _pace(FieldPacing pacing, int entries) {
  Map<String, Object?> part(Map<String, PaceStats> all, Set<String> votes) {
    final ranked = all.entries.toList()
      ..sort((a, b) => b.value.pictures.compareTo(a.value.pictures));
    return {
      for (final MapEntry(key: name, value: p) in _keepVotes(
        ranked,
        entries,
        (e) => votes.contains(e.key),
      ))
        name: {
          'pictures': p.pictures,
          'ms': _r(p.ms),
          'late': p.late,
          'over_50': p.over50,
          'over_100': p.over100,
          'worst': _r(p.worst),
          'page': p.page,
          'drawing': p.drawing,
          'due': p.due,
          'missed': p.missed,
        },
    };
  }

  final screens = part(pacing.screens, const {'vote'});
  final changes = part(pacing.changes, const {'vote_opens', 'vote_ends'});
  return {
    if (screens.isNotEmpty) 'screens': screens,
    if (changes.isNotEmpty) 'changes': changes,
  };
}

/// The time a request spent outside the server's own count.
double? _outside(HttpRecord q) => switch ((q.roundTrip, q.serverTotal)) {
  (final round?, final total?) => round > total ? round - total : 0,
  _ => null,
};

/// The requests of [asked] that look like a cold start, at most ten, each
/// with how long the phone had asked nothing before it (`gap_s`).
List<Map<String, Object?>> coldStarts(List<HttpRecord> asked) {
  final outside = [for (final q in asked) ?_outside(q)];
  final connect = [for (final q in asked) ?q.serverConnect];
  double usual(List<double> values) =>
      values.length < 3 ? 0 : (median(values) ?? 0);
  final usualOutside = usual(outside);
  final usualConnect = usual(connect);
  final byTime = [...asked]..sort((a, b) => a.queuedAt.compareTo(b.queuedAt));
  final cold = <Map<String, Object?>>[];
  for (final (i, q) in byTime.indexed) {
    final out = _outside(q);
    final kind = switch ((out, q.serverConnect)) {
      (_, final c?) when c > _over(usualConnect, coldConnectOver, 4) =>
        'db_wake',
      (final o?, _) when o > _over(usualOutside, coldBootOver, 3) => 'boot',
      _ => null,
    };
    if (kind == null) continue;
    final before = i == 0 ? null : byTime[i - 1];
    cold.add({
      'kind': kind,
      'path': '${q.method} ${q.path}',
      'round': ?_r(q.roundTrip),
      'server': ?_r(q.serverTotal),
      'connect': ?_r(q.serverConnect),
      'outside': ?_r(out),
      if (before != null)
        'gap_s': ((q.queuedAt - before.queuedAt) / 1000).roundToDouble(),
    });
    if (cold.length == 10) break;
  }
  return cold;
}

double _over(double usual, double by, double times) =>
    usual + by > usual * times ? usual + by : usual * times;

/// Up to [most] of [values] (the ones that happened), spread over their
/// range: all of them when there are few, else the smallest, the largest
/// and evenly between.
List<double> spreadOf(Iterable<double?> values, int most) {
  final seen = values.whereType<double>().toList()..sort();
  if (seen.length <= most) return [for (final v in seen) _r(v)!];
  return [
    for (var i = 0; i < most; i++)
      _r(seen[(i * (seen.length - 1) / (most - 1)).round()])!,
  ];
}

/// There may be just one pick and one lock in a game full of repeated
/// actions. Keep their measurements when trimming the least frequent groups.
Iterable<T> _keepVotes<T>(List<T> ranked, int limit, bool Function(T) vote) {
  if (ranked.length <= limit) return ranked;
  return ranked
      .where(vote)
      .followedBy(ranked.where((item) => !vote(item)))
      .take(limit);
}

/// [items] grouped by [key], the biggest group first.
List<(String, List<T>)> _grouped<T>(Iterable<T> items, String Function(T) key) {
  final groups = <String, List<T>>{};
  for (final item in items) {
    groups.putIfAbsent(key(item), () => []).add(item);
  }
  return [for (final e in groups.entries) (e.key, e.value)]
    ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
}

double? _r(double? ms) => ms == null ? null : (ms * 10).round() / 10;

int droppedSockets(FieldRecorder recorder) =>
    recorder.sockets.where((s) => s.state && s.what == 'disconnected').length;

/// Keep only the words used by observe.summary.device. No browser version,
/// device model or other free text in a queued report.
String coarseAgent(String agent) {
  final lower = agent.toLowerCase();
  return [
    for (final group in const [
      ['android', 'iphone', 'ipad', 'windows', 'mac os', 'cros', 'linux'],
      [
        'samsungbrowser',
        'edg/',
        'firefox',
        'fxios',
        'crios',
        'chrome',
        'safari',
      ],
    ])
      group.firstWhere(lower.contains, orElse: () => 'other'),
  ].join(' ');
}
