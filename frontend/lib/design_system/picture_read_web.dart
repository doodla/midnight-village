import 'dart:async';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

import '../core/healing/healing.dart';
import 'picture_read_stub.dart' as local;

/// Use Flutter's asset URL. A failed picture can need a new copy from
/// both the service worker and the browser's own HTTP cache.
Future<ByteData> fetchPictureBytes(
  AssetBundle bundle,
  String key, {
  required bool refresh,
}) {
  if (!identical(bundle, rootBundle) || !key.endsWith('.webp')) {
    return local.fetchPictureBytes(bundle, key, refresh: refresh);
  }
  final controller = web.AbortController();
  Future<ByteData> fetch() async {
    final response = await web.window
        .fetch(
          ui_web.assetManager.getAssetUrl(key).toJS,
          web.RequestInit(
            cache: refresh ? 'reload' : 'default',
            signal: controller.signal,
          ),
        )
        .toDart;
    if (response.status != 200 || response.headers.has('Content-Range')) {
      controller.abort();
      throw FlutterError('Unable to load asset: "$key".');
    }
    final bytes = await response.arrayBuffer().toDart;
    return bytes.toDart.asByteData();
  }

  // The body can stop halfway through even if the headers came at once.
  // Free the connection too, so retries on a slow line can get through.
  const limit = HealTiming();
  return fetch().timeout(
    limit.lostAfter,
    onTimeout: () {
      controller.abort();
      throw TimeoutException('Picture did not arrive', limit.lostAfter);
    },
  );
}
