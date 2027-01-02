import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/api/api_exception.dart';
import 'package:midnight_village/core/perf/breakage.dart';
import 'package:midnight_village/core/perf/field_beacon.dart';
import 'package:midnight_village/core/perf/field_recorder.dart';
import 'package:midnight_village/core/perf/field_summary.dart';
import 'package:midnight_village/core/perf/perf.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';

// The app breaks: counted by screen, where and what, from closed lists, and
// sent by itself. Never the error's words.

const _secret = 'Ana is the Werewolf';

void main() {
  late FieldRecorder recorder;

  setUp(() {
    recorder = FieldRecorder(now: () => 0, controlAt: (_, _) => null);
    Perf.recorder = recorder;
  });
  tearDown(() => Perf.recorder = const PerfOff());

  /// Runs [app] heard, and puts Flutter's own handler back. Answers with what
  /// was handed on, past the app: to the browser, on the web.
  Future<List<Object>> heard(Future<void> Function() app) async {
    final before = FlutterError.onError;
    FlutterError.onError = (_) {};
    final handedOn = <Object>[];
    try {
      runZonedGuarded(
        () => hearBreakage(app),
        (error, _) => handedOn.add(error),
      );
      await Future<void>.delayed(Duration.zero);
    } finally {
      FlutterError.onError = before;
    }
    return handedOn;
  }

  test('what nobody caught is counted, now and later, and handed on once as '
      'with no one listening', () async {
    final handedOn = await heard(() async {
      unawaited(
        Future<void>.error(DioException(requestOptions: RequestOptions())),
      );
      Timer.run(() => throw StateError(_secret));
      throw const FormatException(_secret);
    });
    expect(recorder.errors.byScreen, {
      'opening': {'async request': 1, 'async state': 1, 'async format': 1},
    });
    expect(
      handedOn,
      unorderedEquals([isA<DioException>(), isStateError, isFormatException]),
    );
  });

  test('an error\'s kind goes by its class', () {
    BrokeWhat kind(void Function() f) {
      try {
        f();
      } catch (e) {
        return whatOf(e);
      }
      return fail('nothing thrown');
    }

    Object? nothing;
    const Object word = 'word';
    expect(kind(() => nothing!), BrokeWhat.type);
    expect(kind(() => word as int), BrokeWhat.type);
    expect(kind(() => <int>[][3]), BrokeWhat.range);
    expect(kind(() => <int>[].first), BrokeWhat.state);
    expect(kind(() => const <int>[].add(1)), BrokeWhat.unsupported);
    expect(kind(() => throw FlutterError(_secret)), BrokeWhat.flutter);
    expect(kind(() => throw ArgumentError(_secret)), BrokeWhat.other);
  });

  test('a failed request counts as one, as the services throw it too', () {
    for (final error in [
      DioException(requestOptions: RequestOptions()),
      NetworkException.unanswered,
      const ServerException(500),
    ]) {
      expect(whatOf(error), BrokeWhat.request, reason: '$error');
    }
  });

  test('Flutter\'s own errors say where: every library it names', () async {
    await heard(() async {
      for (final library in [
        'widgets library',
        'rendering library',
        'gesture',
        'scheduler library',
        'image resource service',
      ]) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: StateError(_secret), library: library),
        );
      }
    });
    expect(recorder.errors.byScreen, {
      'opening': {
        'widgets state': 1,
        'rendering state': 1,
        'gestures state': 1,
        'scheduler state': 1,
        'other state': 1,
      },
    });
  });

  test('an error in every frame only counts up', () {
    for (var i = 0; i < 5000; i++) {
      recorder.broke(BrokeWhere.widgets, BrokeWhat.type);
    }
    expect(recorder.errors.byScreen, {
      'opening': {'widgets type': 5000},
    });
  });

  test('errors alone are worth a summary, which holds none of their words', () {
    recorder
      ..screen('night')
      ..broke(BrokeWhere.widgets, whatOf(StateError(_secret)));
    final sent = <String>[];
    FieldBeacon(
      recorder: recorder,
      commit: 'faf62a1',
      send: (summary) {
        sent.add(summary);
        return true;
      },
    ).hidden();

    expect(sent.single, contains('"errors":{"night":{"widgets state":1}}'));
    expect(sent.single, isNot(contains('Werewolf')));
    expect(recorder.errors.byScreen, isEmpty);
    expect(fieldSummary(recorder, commit: 'faf62a1', end: 'hidden'), isNull);
  });

  test('very many kinds of error still make a summary: the commonest', () {
    final screens = [for (final screen in AppScreen.values) screen.name];
    for (final (i, screen) in screens.indexed) {
      recorder.screen(screen);
      for (final where in BrokeWhere.values) {
        for (final what in BrokeWhat.values) {
          recorder.broke(where, what);
        }
      }
      for (var n = 0; n < i; n++) {
        recorder.broke(BrokeWhere.widgets, BrokeWhat.type);
      }
    }
    final sent = fieldSummaryJson(recorder, commit: 'faf62a1', end: 'hidden');

    expect(sent, isNotNull);
    final errors = (jsonDecode(sent!) as Map)['errors'] as Map;
    expect(errors.keys.first, screens.last);
    expect(
      (errors[screens.last] as Map).entries.first,
      isA<MapEntry<dynamic, dynamic>>()
          .having((e) => e.key, 'kind', 'widgets type')
          .having((e) => e.value, 'times', screens.length),
    );
  });

  test('a summary the phone could not send keeps its errors for the next', () {
    recorder
      ..screen('night')
      ..broke(BrokeWhere.widgets, BrokeWhat.type);
    final tried = <String>[];
    final beacon = FieldBeacon(
      recorder: recorder,
      commit: 'faf62a1',
      send: (summary) {
        tried.add(summary);
        return tried.length > 1; // refused once
      },
    )..hidden();
    expect(recorder.errors.byScreen, {
      'night': {'widgets type': 1},
    });

    recorder.broke(BrokeWhere.widgets, BrokeWhat.type);
    beacon.hidden();

    expect(tried.last, contains('"errors":{"night":{"widgets type":2}}'));
    expect(recorder.errors.byScreen, isEmpty);
  });
}
