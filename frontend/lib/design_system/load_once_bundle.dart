import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart'
    show WidgetsBinding, WidgetsBindingObserver;

import '../core/healing/healing.dart';
import '../core/update/stale_smell.dart';
import '../core/websocket/network_returns_stub.dart'
    if (dart.library.js_interop) '../core/websocket/network_returns_web.dart';
import 'picture_read_stub.dart'
    if (dart.library.js_interop) 'picture_read_web.dart';

/// The bundle the app's pictures are read from ([DefaultAssetBundle] over
/// the app, and `SkinLoader`): on the web, [LoadOnceBundle] over the root
/// bundle; elsewhere the root bundle itself (no network under it).
final AssetBundle appAssets = kIsWeb ? LoadOnceBundle(rootBundle) : rootBundle;

/// Capture the read as soon as a decoder starts. A later failure (including
/// bad bytes returned with a 200) must never evict a replacement for it.
/// After a successful warm, a decoder failure at another size says nothing
/// about the file. During a warm, only its fixed set of decodes can reject
/// the bytes. Neither a held portrait nor the board can start a request.
VoidCallback discardThisRead(AssetBundle bundle, String path) {
  if (bundle is! LoadOnceBundle) return () => bundle.evict(path);
  final read = bundle._reads[path];
  return () {
    if (read == null || !identical(bundle._reads[path], read)) return;
    if (bundle._warm.containsKey(path) || bundle._verified.contains(path)) {
      return;
    }
    bundle.evict(path);
  };
}

/// The provider starts the read, so it can identify its bytes even when
/// several sizes decode together or a listener joins an older stream.
class ArtAsset extends ExactAssetImage {
  const ArtAsset(super.assetName, {super.scale});

  @override
  Future<AssetBundleImageKey> obtainKey(ImageConfiguration configuration) {
    final source = configuration.bundle;
    if (source is LoadOnceBundle) {
      final copy = source._replacement[keyName];
      if (copy != null) {
        return SynchronousFuture(_PictureKey(source, keyName, scale, copy));
      }
    }
    return super.obtainKey(configuration);
  }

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

/// When the raw bytes have been retired, a bitmap still on screen must
/// not certify that a new download of that path decodes successfully.
class _PictureKey extends AssetBundleImageKey {
  const _PictureKey(AssetBundle bundle, String name, double scale, this.copy)
    : super(bundle: bundle, name: name, scale: scale);

  final int copy;

  @override
  bool operator ==(Object other) =>
      other is _PictureKey && other.copy == copy && super == other;

  @override
  int get hashCode => Object.hash(super.hashCode, copy);
}

/// Reads each file once per run and hands the same bytes to every later
/// read. A picture is decoded at each size it is drawn (`ArtImage.decodedFor`:
/// a role's portrait in a held face and in a thumbnail), and every decode
/// reads the file: on the web each read is a request, so without this one
/// picture crosses the network once per size, the later ones as
/// revalidations the server must answer. A read that fails is forgotten, so
/// the next one asks again. For pictures that could give a card away,
/// [warmTogether] decides when to ask again, independently of any reveal.
class LoadOnceBundle extends AssetBundle with WidgetsBindingObserver {
  LoadOnceBundle(this._inner, {Stream<void> Function() online = networkReturns})
    : _online = online;

  final Stream<void> Function() _online;
  StreamSubscription<void>? _returns;

  final AssetBundle _inner;
  final _reads = <String, Future<ByteData>>{};
  final _warm = <String, _WarmRead>{};
  final _verified = <String>{};
  final _refresh = <String>{};
  final _replacement = <String, int>{};
  bool _paused = false;

  /// A mounted picture that is waiting for the same failed request
  /// should redraw as soon as the shared retry succeeds. Otherwise the
  /// picture owns its normal retry, e.g. when just one resize failed.
  VoidCallback? whenWarm(String path, VoidCallback redraw) {
    final warm = _warm[path];
    if (warm == null || _verified.contains(path)) return null;
    warm.waiting.add(redraw);
    return () => warm.waiting.remove(redraw);
  }

  /// The first precache (normally at startup) can already prove a file
  /// sound. Only trust a decode which started this read: a listener on an
  /// older cached stream cannot certify bytes downloaded in its place.
  Future<bool> precache(String key, Future<bool> Function() decode) {
    if (_reads.containsKey(key)) return decode();
    final result = decode();
    final read = _reads[key];
    if (read == null) return result;
    return result.then((ok) {
      if (ok && identical(_reads[key], read) && !_warm.containsKey(key)) {
        _verified.add(key);
      }
      return ok;
    });
  }

  /// Start every missing read now. [decode] checks the same sizes for each
  /// player and returns true if any of them decoded the file. Until the
  /// returned callback runs, even a lost picture is asked for on its own
  /// schedule. A hold can share an outstanding read or its failure, but
  /// never causes a request for one particular role.
  VoidCallback warmTogether(
    Iterable<String> paths,
    Future<bool> Function(String key) decode,
  ) {
    final keys = paths.toSet();
    if (keys.isEmpty) return () {};
    if (_warm.isEmpty) {
      final binding = WidgetsBinding.instance;
      _paused =
          binding.lifecycleState != null &&
          binding.lifecycleState != ui.AppLifecycleState.resumed;
      binding.addObserver(this);
      _returns = _online().listen((_) {
        if (!_paused) _returned();
      });
    }
    for (final key in keys) {
      final warm = _warm.putIfAbsent(key, () => _WarmRead(decode));
      // A resize can change which widths the next retry should warm.
      warm.decode = decode;
      warm.users++;
      if (warm.users == 1 && !_verified.contains(key)) _start(key, warm);
    }
    var released = false;
    return () {
      if (released) return;
      released = true;
      for (final key in keys) {
        final warm = _warm[key]!;
        if (--warm.users != 0) continue;
        _warm.remove(key);
        // A dependency change can move a surviving picture out of this
        // group. Let it try its new bundle after unmounts have completed.
        if (warm.waiting.isNotEmpty) scheduleMicrotask(warm.wake);
        if (!warm.failed) continue;
        warm.retry?.cancel();
        _retire(key);
      }
      if (_warm.isEmpty) {
        WidgetsBinding.instance.removeObserver(this);
        unawaited(_returns?.cancel());
        _returns = null;
      }
    };
  }

  @override
  void didChangeAppLifecycleState(ui.AppLifecycleState state) {
    final paused = state != ui.AppLifecycleState.resumed;
    if (_paused == paused) return;
    _paused = paused;
    if (_paused) {
      for (final warm in _warm.values) {
        warm.retry?.cancel();
        warm.retry = null;
      }
    } else {
      _returned();
    }
  }

  // Same policy as readOnReturn. If a read was already under way, give
  // it a chance to finish, then retry once if it failed across the gap.
  void _returned() {
    for (final MapEntry(:key, value: warm) in _warm.entries) {
      if (_verified.contains(key)) continue;
      warm.attempt = 0;
      if (warm.failed) {
        _retry(key, warm);
      } else {
        warm.returned = true;
      }
    }
  }

  void _start(String key, _WarmRead warm) {
    // Start the bytes even if a decoded size is still in Flutter's cache.
    final read = load(key);
    void checked(bool valid) {
      if (!identical(_reads[key], read) ||
          !identical(_warm[key], warm) ||
          warm.failed) {
        return;
      }
      if (valid) {
        _verified.add(key);
        warm.attempt = 0;
        warm.returned = false;
        warm.wake();
      } else {
        _lost(key);
      }
    }

    Future.sync(
      () => warm.decode(key),
    ).then(checked, onError: (Object _) => checked(false));
  }

  void _retry(String key, _WarmRead warm) {
    warm.retry?.cancel();
    warm.retry = null;
    warm.failed = false;
    warm.returned = false;
    _retire(key);
    _start(key, warm);
  }

  void _retire(String key) {
    if (_reads.remove(key) == null) return;
    _refresh.add(key);
    _replacement.update(key, (copy) => copy + 1, ifAbsent: () => 1);
  }

  void _lost(String key) {
    _verified.remove(key);
    final warm = _warm[key];
    if (warm == null) {
      _retire(key);
      return;
    }
    // Several decoded sizes may fail together. Keep that read until the
    // retry, so an intervening touch cannot start another request.
    if (warm.failed) return;
    warm.failed = true;
    if (_paused) return;
    if (warm.returned) {
      _retry(key, warm);
      return;
    }
    warm.retry = Timer(
      const HealTiming().retryAfter(warm.attempt++),
      () => _retry(key, warm),
    );
  }

  @override
  Future<ByteData> load(String key) => _reads.putIfAbsent(key, () {
    // A silent opening picture must not block the rest of startup, nor a
    // silent portrait keep every future reveal waiting for the same bytes.
    final read = fetchPictureBytes(_inner, key, refresh: _refresh.remove(key));
    read.then<void>(
      (_) {},
      onError: (Object _) {
        // The failed read may already have been evicted and replaced. A
        // later reveal must still find that replacement here.
        if (!identical(_reads[key], read)) return;
        _lost(key);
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
    _lost(key);
    _inner.evict(key);
  }

  @override
  void clear() {
    _verified.clear();
    for (final key in _reads.keys.toList()) {
      _retire(key);
    }
    _inner.clear();
    for (final MapEntry(:key, value: warm) in _warm.entries) {
      warm.retry?.cancel();
      _retry(key, warm);
    }
  }
}

class _WarmRead {
  _WarmRead(this.decode);

  Future<bool> Function(String key) decode;
  int users = 0;
  int attempt = 0;
  bool failed = false;
  bool returned = false;
  Timer? retry;
  final waiting = <VoidCallback>{};

  void wake() {
    for (final redraw in waiting.toList()) {
      if (waiting.remove(redraw)) redraw();
    }
  }
}
