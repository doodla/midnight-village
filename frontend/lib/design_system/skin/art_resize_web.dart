import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';
import 'package:web/web.dart' as web;

import '../load_once_bundle.dart';

@JS('ImageDecoder')
external JSFunction? get _imageDecoder;

/// Start one worker alongside the opening artwork. No picture waits for the
/// script to arrive. As elsewhere, Flutter can decode the file on its own.
void warmArtDecoder() {
  if (ui_web.browser.isChromium && _imageDecoder != null) {
    _decoder ??= _Decoder();
  }
}

_Decoder? _decoder;

/// Only the skin's static WebPs go through the worker. The outer ResizeImage
/// keeps its cache key (path, bundle, scale and width) either way.
ExactAssetImage artAsset(String path, int width) =>
    _decoder != null && path.endsWith('.webp')
    ? _Webp(path, width)
    : ArtAsset(path);

class _Webp extends ArtAsset {
  const _Webp(super.assetName, this.width);

  final int width;

  @override
  ImageStreamCompleter startDecode(
    AssetBundleImageKey key,
    ImageDecoderCallback decode,
  ) => _PendingArt(_load(key));

  Future<ImageInfo> _load(AssetBundleImageKey key) async {
    final data = await key.bundle.load(key.name);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final bitmap = await _decoder!.decode(bytes, width);
    if (bitmap != null) {
      try {
        // Flutter takes ownership of the transferred bitmap on success.
        return ImageInfo(
          image: await ui_web.createImageFromImageBitmap(bitmap),
          scale: key.scale,
          debugLabel: key.name,
        );
      } on Object {
        bitmap.close();
      }
    }
    // If the worker fails, reuse these bytes. A bad file still reaches
    // ResizeImage's normal eviction and retry path.
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: width,
      allowUpscaling: false,
    );
    try {
      return ImageInfo(
        image: (await codec.getNextFrame()).image,
        scale: key.scale,
        debugLabel: key.name,
      );
    } finally {
      codec.dispose();
    }
  }
}

/// Eviction can drop the last listener while a bitmap is on its way.
class _PendingArt extends OneFrameImageStreamCompleter {
  _PendingArt(super.image);

  bool _gone = false;

  @override
  void onDisposed() {
    _gone = true;
    super.onDisposed();
  }

  @override
  void setImage(ImageInfo image) {
    if (_gone) {
      image.dispose();
    } else {
      super.setImage(image);
    }
  }
}

extension type _Request._(JSObject _) implements JSObject {
  external factory _Request({
    required int id,
    required int width,
    required JSUint8Array bytes,
  });
}

extension type _Reply(JSObject _) implements JSObject {
  external int get id;
  external web.ImageBitmap? get bitmap;
}

class _Decoder {
  _Decoder() {
    try {
      _worker =
          web.Worker(
              'art_resize.js'.toJS,
              web.WorkerOptions(name: 'art-resize'),
            )
            ..onmessage = _received.toJS
            ..onmessageerror = _failed.toJS
            ..onerror = _failed.toJS;
      // A silent script never gets a job, so its per-job timeout cannot
      // clean it up. Pictures use Flutter immediately while we wait.
      _startup = Timer(const Duration(seconds: 3), _stop);
    } on Object {
      // Workers unavailable or forbidden by the host.
    }
  }

  bool ready = false;
  web.Worker? _worker;
  Timer? _startup;
  int _id = 0;
  final _pending = <int, Completer<web.ImageBitmap?>>{};

  Future<web.ImageBitmap?> decode(Uint8List bytes, int width) async {
    final worker = _worker;
    if (!ready || worker == null) return null;
    final id = ++_id;
    final result = _pending[id] = Completer<web.ImageBitmap?>();
    try {
      // Copy, never transfer: the asset bundle still owns the source bytes
      // and another width (or the fallback) can need them again.
      worker.postMessage(_Request(id: id, width: width, bytes: bytes.toJS));
      return await result.future.timeout(const Duration(seconds: 3));
    } on Object {
      _stop();
      return null;
    }
  }

  void _received(web.MessageEvent event) {
    final reply = event.data as _Reply;
    if (reply.id == 0) {
      _startup?.cancel();
      ready = _worker != null;
      return;
    }
    final waiter = _pending.remove(reply.id);
    if (waiter == null) {
      reply.bitmap?.close();
    } else {
      waiter.complete(reply.bitmap);
    }
  }

  void _failed(web.Event event) {
    event.preventDefault();
    _stop();
  }

  void _stop() {
    _startup?.cancel();
    ready = false;
    _worker?.terminate();
    _worker = null;
    for (final result in _pending.values) {
      result.complete(null);
    }
    _pending.clear();
  }
}

/// Space speculative decodes out by browser frames. If Flutter already
/// has work, let it finish. Otherwise endOfFrame would request a new
/// full-screen drawing just to start another offscreen decode.
Future<void> yieldForArt() {
  final scheduler = SchedulerBinding.instance;
  if (scheduler.hasScheduledFrame) return scheduler.endOfFrame;
  final tick = Completer<void>();
  web.window.requestAnimationFrame(((double _) => tick.complete()).toJS);
  return tick.future;
}
