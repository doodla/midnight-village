import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../core/update/stale_smell.dart';

/// The bundle the app's pictures are read from ([DefaultAssetBundle] over
/// the app, and `SkinLoader`): on the web, [LoadOnceBundle] over the root
/// bundle; elsewhere the root bundle itself (no network under it).
final AssetBundle appAssets = kIsWeb ? LoadOnceBundle(rootBundle) : rootBundle;

/// Capture the read as soon as a decoder starts. A later failure (including
/// bad bytes returned with a 200) must never evict a replacement for it.
VoidCallback discardThisRead(AssetBundle bundle, String path) {
  if (bundle is! LoadOnceBundle) return () => bundle.evict(path);
  final read = bundle._reads[path];
  return () {
    if (read == null || !identical(bundle._reads[path], read)) return;
    bundle.evict(path);
  };
}

/// The provider starts the read, so it can identify its bytes even when
/// several sizes decode together or a listener joins an older stream.
class ArtAsset extends ExactAssetImage {
  const ArtAsset(super.assetName, {super.scale});

  @override
  ImageStreamCompleter loadImage(
    AssetBundleImageKey key,
    ImageDecoderCallback decode,
  ) {
    final stream = startDecode(key, decode);
    final discard = discardThisRead(key.bundle, key.name);
    stream.addEphemeralErrorListener((_, _) {
      discard();
      // A sliced picture uses the plain asset key. A failed decode
      // otherwise stays pending, so every retry gets the same error.
      // Memory pressure drops pending entries but keeps live listeners.
      // Look up only tracked streams, leaving a ready replacement alone.
      final cache = PaintingBinding.instance.imageCache;
      final status = cache.statusForKey(key);
      if (status.tracked &&
          !status.keepAlive &&
          identical(cache.putIfAbsent(key, () => stream), stream)) {
        cache.evict(key);
      }
    });
    return stream;
  }

  /// Start the bundle read synchronously, before awaiting its bytes.
  @protected
  ImageStreamCompleter startDecode(
    AssetBundleImageKey key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _codec(key, decode),
    scale: key.scale,
    debugLabel: key.name,
  );

  // AssetBundleImageProvider's default loader evicts the key on a
  // FlutterError before we can check whether its stream was replaced.
  Future<ui.Codec> _codec(
    AssetBundleImageKey key,
    ImageDecoderCallback decode,
  ) async => decode(await key.bundle.loadBuffer(key.name));
}

/// Reads each file once per run and hands the same bytes to every later
/// read. A picture is decoded at each size it is drawn (`ArtImage.decodedFor`:
/// a role's portrait in a held face and in a thumbnail), and every decode
/// reads the file: on the web each read is a request, so without this one
/// picture crosses the network once per size, the later ones as
/// revalidations the server must answer. A read that fails is forgotten, so
/// the next one asks again.
class LoadOnceBundle extends AssetBundle {
  LoadOnceBundle(this._inner);

  final AssetBundle _inner;
  final _reads = <String, Future<ByteData>>{};

  @override
  Future<ByteData> load(String key) => _reads.putIfAbsent(key, () {
    final read = _inner.load(key);
    read.then<void>(
      (_) {},
      onError: (Object _) {
        // The failed read may already have been evicted and replaced. A
        // later reveal must still find that replacement here.
        if (!identical(_reads[key], read)) return;
        _reads.remove(key);
        // A file the page cannot read: the build may be out of date.
        StaleSmell.report();
      },
    );
    return read;
  });

  @override
  Future<ImmutableBuffer> loadBuffer(String key) async {
    final bytes = await load(key);
    return ImmutableBuffer.fromUint8List(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      _inner.loadString(key, cache: cache);

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) => _inner.loadStructuredData(key, parser);

  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) => _inner.loadStructuredBinaryData(key, parser);

  @override
  void evict(String key) {
    _reads.remove(key);
    _inner.evict(key);
  }

  @override
  void clear() {
    _reads.clear();
    _inner.clear();
  }
}
