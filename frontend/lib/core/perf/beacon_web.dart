import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'field_beacon.dart';
import 'field_delivery.dart';
import 'field_queue.dart';

class _BrowserStore implements FieldStore {
  web.Storage get storage => web.window.localStorage;
  @override
  Iterable<String> keys() sync* {
    for (var i = 0; i < storage.length; i++) {
      if (storage.key(i) case final key?) yield key;
    }
  }

  @override
  String? read(String key) => storage.getItem(key);
  @override
  void write(String key, String body) => storage.setItem(key, body);
  @override
  void remove(String key) => storage.removeItem(key);
}

/// A simple cross-origin request, even at pagehide. Keepalive allows it to
/// finish after closure. Only the saved report's 204 acknowledges delivery.
Future<int> _post(String url, String body) async {
  final controller = web.AbortController();
  final timeout = Timer(const Duration(seconds: 15), () => controller.abort());
  try {
    final response = await web.window
        .fetch(
          url.toJS,
          web.RequestInit(
            method: 'POST',
            body: web.Blob(
              [body.toJS].toJS,
              web.BlobPropertyBag(type: 'text/plain'),
            ),
            credentials: 'omit',
            referrerPolicy: 'no-referrer',
            redirect: 'error',
            keepalive: true,
            signal: controller.signal,
          ),
        )
        .toDart;
    return response.status;
  } finally {
    timeout.cancel();
  }
}

FieldDelivery deliveryFor(String url) => FieldDelivery(
  queue: FieldQueue(endpoint: url, store: _BrowserStore()),
  post: (body) => _post(url, body),
);

void watchField(FieldBeacon beacon, FieldDelivery delivery) {
  void resume(web.Event _) {
    beacon.retry();
    delivery.restore();
  }

  web.document.addEventListener(
    'visibilitychange',
    ((web.Event event) {
      if (web.document.visibilityState == 'hidden') {
        beacon.hidden();
      } else {
        resume(event);
      }
    }).toJS,
  );
  web.window.addEventListener(
    'pagehide',
    ((web.Event _) => beacon.hidden()).toJS,
  );
  web.window.addEventListener('pageshow', resume.toJS);
  web.window.addEventListener('online', resume.toJS);
  web.window.addEventListener(
    'offline',
    ((web.Event _) => beacon.offline()).toJS,
  );
  Timer.run(delivery.restore);
}
