import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/perf/field_delivery.dart';
import 'package:midnight_village/core/perf/field_queue.dart';

class _Storage implements FieldStore {
  final data = <String, String>{};
  bool blocked = false;
  int? quota;

  Map<String, String> get contents {
    if (blocked) throw StateError('storage refused');
    return data;
  }

  @override
  Iterable<String> keys() => contents.keys;
  @override
  String? read(String key) => contents[key];
  @override
  void write(String key, String body) {
    if (contents.length == quota) throw StateError('quota');
    contents[key] = body;
  }

  @override
  void remove(String key) => contents.remove(key);
}

const summary = '{"end":"end_board","v":1}';

void main() {
  late _Storage store;
  late DateTime now;
  late List<String> calls;
  late int status;
  FieldDelivery open({
    String server = 'one',
    Future<int> Function(String)? post,
  }) => FieldDelivery(
    queue: FieldQueue(endpoint: server, store: store, now: () => now),
    post:
        post ??
        (body) async {
          calls.add(body);
          return status;
        },
  );

  setUp(() {
    now = DateTime.utc(2026);
    store = _Storage();
    calls = [];
    status = 204;
  });

  test(
    'persists before fetch and retries an interrupted acknowledgement with the original ID',
    () {
      fakeAsync((clock) {
        final never = Completer<int>();
        final first = open(
          post: (body) {
            expect(store.data.values.single, body);
            calls.add(body);
            return never.future;
          },
        );
        expect(first.enqueue(summary), isTrue);
        first.restore();
        expect(calls, hasLength(1));
        open()
          ..restore()
          ..restore();
        clock.flushMicrotasks();
        expect(calls, [calls.first, calls.first]);
        expect(
          jsonDecode(calls.first)['delivery_id'],
          matches(r'^[a-f0-9]{32}$'),
        );
        expect(store.data, isEmpty);
      });
    },
  );

  test('separate tabs and identical games cannot erase each other', () {
    fakeAsync((clock) {
      final one = Completer<int>();
      final two = Completer<int>();
      open(post: (_) => one.future).enqueue(summary);
      final earlier = store.data.keys.single;
      open(post: (_) => two.future).enqueue(summary);
      expect(store.data.length, 2);
      expect(store.data.values.toSet(), hasLength(2));
      two.complete(204);
      clock.flushMicrotasks();
      expect(store.data.keys.single, earlier);
      one.complete(204);
      clock.flushMicrotasks();
      expect(store.data, isEmpty);
    });
  });

  test(
    'backoff covers offline, throttles, wrong responses and server failure',
    () {
      fakeAsync((clock) {
        final replies = [0, 429, 503, 200, 204].iterator;
        open(
          post: (body) async {
            calls.add(body);
            replies.moveNext();
            if (replies.current == 0) throw StateError('offline');
            return replies.current;
          },
        ).enqueue(summary);
        for (final seconds in [2, 4, 8, 16]) {
          clock.flushMicrotasks();
          expect(store.data.length, 1);
          final n = calls.length;
          clock.elapse(
            Duration(seconds: seconds) - const Duration(milliseconds: 1),
          );
          expect(calls.length, n);
          clock.elapse(const Duration(milliseconds: 1));
        }
        expect(calls.length, 5);
        expect(calls.toSet().length, 1);
        expect(store.data, isEmpty);
        expect(clock.nonPeriodicTimerCount, 0);
      });
    },
  );

  test('reconnect skips backoff even when storage is disabled', () {
    fakeAsync((clock) {
      store.blocked = true;
      status = 503;
      final tab = open()
        ..restore()
        ..enqueue(summary);
      clock.flushMicrotasks();
      status = 204;
      tab.restore();
      clock.elapse(const Duration(minutes: 1));
      expect(calls, [calls.first, calls.first]);
      expect(store.data, isEmpty);
    });
  });

  test(
    'malformed, rejected or expired entries cannot block a fresh report',
    () {
      fakeAsync((clock) {
        final deadTab = open(post: (_) => Completer<int>().future);
        deadTab.enqueue(summary);
        final key = store.data.keys.single;
        store.data['other'] = 'private';
        open(server: 'two').restore();
        expect(calls, isEmpty);
        now = now.add(FieldQueue.lifetime);
        open().restore();
        expect(store.data.containsKey(key), isFalse);
        deadTab.enqueue(summary);
        store.data[store.data.keys.last] = '{';
        for (var i = 0; i < 3; i++) {
          deadTab.enqueue(summary);
        }
        final replies = [400, 413, 204].iterator;
        open(
          post: (body) async {
            calls.add(body);
            replies.moveNext();
            return replies.current;
          },
        ).restore();
        clock.flushMicrotasks();
        expect(calls.length, 3);
        expect(store.data, {'other': 'private'});
        expect(clock.nonPeriodicTimerCount, 0);
      });
    },
  );

  test('a persistent error for one game cannot starve later reports', () {
    fakeAsync((clock) {
      final closed = open(post: (_) => Completer<int>().future);
      closed.enqueue(summary);
      closed.enqueue(summary);
      final first = store.data.values.first;
      final second = store.data.values.last;
      open(
        post: (body) async {
          calls.add(body);
          return body == first ? 503 : 204;
        },
      ).restore();
      clock.elapse(const Duration(seconds: 2));
      expect(calls, [first, second, first]);
      expect(store.data.values.single, first);
    });
  });

  test(
    'a sibling acknowledgement stops replay without losing memory-only reports',
    () {
      fakeAsync((clock) {
        status = 503;
        final tab = open()..enqueue(summary);
        clock.flushMicrotasks();
        store.blocked = true;
        tab.enqueue(summary);
        clock.flushMicrotasks();
        final unsaved = calls.last;
        store.blocked = false;
        store.data.clear();
        tab.restore();
        clock.flushMicrotasks();
        expect(calls, [calls.first, unsaved, unsaved]);
        expect(store.data.values.single, unsaved);
      });
    },
  );

  test('keeps the latest bounded set while offline', () {
    store.quota = FieldQueue.capacity;
    final tab = open(post: (_) => Completer<int>().future);
    for (var i = 0; i < FieldQueue.capacity + 5; i++) {
      tab.enqueue(jsonEncode({'sample': i}));
      now = now.add(const Duration(seconds: 1));
    }
    expect(store.data.length, FieldQueue.capacity);
    expect(jsonDecode(store.data.values.first)['sample'], 5);
  });
}
