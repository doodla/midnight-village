// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
part of 'same_for_every_role.dart';

// The recorder of [sameForEveryRole]: every frame drawn, from the pump's
// first, as the tree's parts (kind, box, fade, words and their whole style,
// paint, what a screen reader has: flags and actions too), every message the
// app sends the platform in it (a buzz, a sound, an announcement), and its
// pixels in tiles, until the screen is at rest by the rest rule.

const _frameStep = Duration(milliseconds: 16);

/// How long the gestures' hold stays down: past a long press and a reveal.
const _holdFor = Duration(seconds: 1);

/// Pixels per logical pixel in the backstop.
const _density = 0.5;

/// Platform channels whose messages are not compared, each with why.
const _unheard = {
  'flutter/assets':
      'the art loading, cached from one phone to the next (what it draws is '
      'compared)',
};

/// A gesture of the standard set on the [at]th tappable part.
class _Gesture {
  const _Gesture(this.at, this.name, {required this.hold});

  final int at;
  final String name;
  final bool hold;

  String get said => '${hold ? 'a hold' : 'a short tap'} on $name';
}

/// A tappable part: what takes the tap and where; [keptBy] the kind it
/// stands in that keeps it from being held.
class _Target {
  const _Target(this.name, this.centre, this.keptBy);

  final String name;
  final Offset centre;
  final Type? keptBy;
  bool get kept => keptBy != null;
}

/// One element of a frame, as recorded (words not yet written as names).
class _Line {
  const _Line(
    this.depth,
    this.kind,
    this.box,
    this.what, {
    this.rect,
    this.parts = const {},
    this.allowed,
  });

  final int depth;
  final String kind;
  final String box;
  final String what;

  /// Where it is on the screen (for the pixels it covers).
  final Rect? rect;

  /// Per Volatile, the words this part is drawn for.
  final Map<String, String> parts;

  /// The allowance it is the part of, across tables.
  final String? allowed;

  String get raw => '$depth|$kind|$box$what|${allowed ?? ''}|$parts';
}

/// A frame's pixels, in tiles [size] of its pixels wide, each a hash.
class _Tiles {
  _Tiles(this.columns, this.hashes);

  static const size = 8;
  final int columns;
  final Int32List hashes;

  static _Tiles of(ByteData bytes, int width, int height) {
    final px = bytes.buffer.asUint32List(bytes.offsetInBytes, width * height);
    final columns = (width + size - 1) ~/ size;
    final hashes = Int32List(columns * ((height + size - 1) ~/ size));
    for (var y = 0; y < height; y++) {
      final row = (y ~/ size) * columns;
      for (var x = 0; x < width; x++) {
        final i = row + x ~/ size;
        hashes[i] = (hashes[i] * 31 + px[y * width + x]) & 0x3fffffff;
      }
    }
    return _Tiles(columns, hashes);
  }

  /// Tile [i] on the screen, in logical pixels.
  Rect tile(int i) {
    const side = size / _density;
    return Rect.fromLTWH(
      (i % columns) * side,
      (i ~/ columns) * side,
      side,
      side,
    );
  }
}

class _Frame {
  _Frame(this.at, this.lines, this.calls, this.words);

  final Duration at;
  final List<_Line> lines;
  final List<String> calls;

  /// What each Volatile read on this frame.
  final Map<String, String> words;
  _Tiles? pixels;
  ui.Image? image;
  late final String raw = lines.map((l) => l.raw).join('\n');
}

/// What one phone did: its frames, its tappable parts at rest (the opening's
/// only), and what made its recording void.
class _Run {
  _Run(this.frames, this.targets, this.problems);

  final List<_Frame> frames;
  final List<_Target> targets;
  final List<String> problems;
}

class _Recorder {
  _Recorder(this.tester, this.same, {required this.across});

  final WidgetTester tester;
  final SameForEveryRole same;
  final bool across;

  static _Recorder? _on;
  static var _hooked = false;

  var _frames = <_Frame>[];
  final _calls = <String>[];
  final _problems = <String>{};
  var _start = DateTime(0);
  var _recording = false;

  TestDefaultBinaryMessenger get _messenger =>
      tester.binding.defaultBinaryMessenger;
  DateTime get _now => tester.binding.clock.now();

  /// Starts hearing every frame and every message to the platform.
  void listen() {
    if (!_hooked) {
      _hooked = true;
      SchedulerBinding.instance.addPersistentFrameCallback(
        (_) => _on?._frame(),
      );
    }
    _on = this;
    late final AllMessagesHandler hear;
    hear = (channel, handler, message) {
      if (_recording && !_unheard.containsKey(channel)) {
        // A screen reader's node numbers count up from one pump to the next.
        _calls.add(
          '$channel ${_said(message)}'.replaceAll(RegExp(r'nodeId: \d+'), ''),
        );
      }
      if (handler != null) return handler(message);
      _messenger.allMessagesHandler = null;
      try {
        return _messenger.send(channel, message);
      } finally {
        _messenger.allMessagesHandler = hear;
      }
    };
    _messenger.allMessagesHandler = hear;
  }

  void stop() {
    _on = null;
    _messenger.allMessagesHandler = null;
  }

  /// [role]'s state from its first frame to rest; with [gesture], from that
  /// gesture on the state at rest to rest again. A run in which a picture
  /// was still loading is run again once it has loaded: a phone that has its
  /// pictures draws each in the frame it is built, not when a decode ends.
  Future<_Run> run(
    String role,
    PumpRole pump, {
    void Function(Duration at)? everyFrame,
    _Gesture? gesture,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final run = await _once(role, pump, everyFrame, gesture);
      if (!_cold || attempt == 3) return run;
      await _loadPictures();
    }
  }

  /// A picture was loading in the run.
  var _cold = false;

  Future<_Run> _once(
    String role,
    PumpRole pump,
    void Function(Duration at)? everyFrame,
    _Gesture? gesture,
  ) async {
    _frames = [];
    _calls.clear();
    _problems.clear();
    _cold = false;
    _start = _now;
    // A gesture's run is compared from the gesture on (its opening is the
    // opening's own run).
    _recording = gesture == null;
    final close = await pump(tester, role);
    _capture();
    await _untilRest(everyFrame);
    final targets = _targets();
    if (gesture != null) {
      _frames = [];
      _calls.clear();
      _start = _now;
      _recording = true;
      if (gesture.at >= targets.length) {
        _mark('no tappable part ${gesture.at + 1}');
      } else {
        final target = targets[gesture.at];
        _mark('${gesture.hold ? 'holds' : 'taps'} ${target.name}');
        // What the screen shows as the finger goes down: what it changes is
        // seen against it.
        _frameBody();
        _capture();
        final finger = await tester.startGesture(target.centre);
        final down = gesture.hold ? _holdFor : fingerFrame * fingerFrames;
        for (var t = Duration.zero; t < down; t += _frameStep) {
          // The finger's first frames are drawn whether or not anything
          // asked for one (finger.dart).
          if (t < fingerFrame * fingerFrames) tester.binding.scheduleFrame();
          await _step();
          everyFrame?.call(t);
        }
        await finger.up();
        await _untilRest(everyFrame);
      }
    }
    _recording = false;
    if (_frames.isNotEmpty) _frames.last.calls.addAll(_calls);
    await close();
    await _develop(_frames);
    return _Run(_merged(_frames), gesture == null ? targets : const [], [
      ..._problems,
    ]);
  }

  Future<void> _loadPictures() async {
    if (imageCache.pendingImageCount == 0) return;
    await tester.runAsync(() async {
      for (var i = 0; i < 200 && imageCache.pendingImageCount > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
  }

  void _mark(String what) =>
      _frames.add(_Frame(Duration.zero, [_Line(0, what, '', '')], [], {}));

  /// Steps of a frame until the screen has been at rest for [quietAtRest].
  Future<void> _untilRest(void Function(Duration at)? everyFrame) async {
    var quiet = Duration.zero;
    for (var t = Duration.zero; quiet < quietAtRest; t += _frameStep) {
      if (t >= settleAtMost) {
        _problems.add(
          'it never came to rest in ${settleAtMost.inSeconds} s, so the '
          'comparison would stop at a length of its own',
        );
        return;
      }
      final atRest = await _step();
      everyFrame?.call(t);
      quiet = atRest ? quiet + _frameStep : Duration.zero;
    }
  }

  /// One step; its frame, if it changed anything or said anything to the
  /// platform, recorded (a frame that changed nothing draws what the one
  /// before it drew).
  Future<bool> _step() async {
    _inStep = true;
    _drawn = false;
    final ({bool atRest, bool painted, bool changed}) step;
    try {
      step = await stepAtRest(tester, _frameStep);
    } finally {
      _inStep = false;
    }
    if (imageCache.pendingImageCount > 0) _cold = true;
    if (_drawn && (step.changed || _calls.isNotEmpty)) {
      _frameBody();
      if (step.painted) _capture();
    }
    return step.atRest;
  }

  var _inStep = false;
  var _drawn = false;

  /// Each frame drawn (a persistent frame callback: the pump's frames too;
  /// a step's is recorded after it).
  void _frame() {
    if (!_recording) return;
    if (_inStep) {
      _drawn = true;
    } else {
      _frameBody();
    }
  }

  void _frameBody() {
    if (imageCache.pendingImageCount > 0) _cold = true;
    final words = <String, String>{};
    for (final MapEntry(:key, :value) in same.volatile.entries) {
      final said = value.read();
      if (said == null || said.isEmpty) continue;
      if (_named(said) case final role?) {
        _problems.add(
          'the Volatile "$key" would erase "$role" ("$said"): take it off',
        );
      }
      words[key] = said;
    }
    _frames.add(_Frame(_now.difference(_start), _lines(), [..._calls], words));
    _calls.clear();
  }

  List<Element> get _roots => switch (same.under) {
    final n? => find.byType(n.part).evaluate().toList(),
    null => [tester.binding.rootElement!],
  };

  List<_Line> _lines() {
    _toScreen.clear();
    final roots = _roots;
    if (roots.isEmpty) return const [_Line(0, 'nothing', '', '')];
    final origin = same.under == null
        ? Offset.zero
        : _corner(roots.first.renderObject, Offset.zero);
    final out = <_Line>[];
    void walk(Element e, int depth) {
      final w = e.widget;
      final object = e is RenderObjectElement ? e.renderObject : null;
      var box = '';
      Rect? rect;
      if (object == null) {
        if (e.renderObject case final RenderBox made
            when made.hasSize && made.attached) {
          rect = _rectOf(made);
        }
      }
      if (object is RenderBox && object.hasSize && object.attached) {
        final s = object.size;
        final corners = [
          for (final p in [
            Offset.zero,
            Offset(s.width, 0),
            Offset(0, s.height),
            Offset(s.width, s.height),
          ])
            _corner(object, p),
        ];
        String at(Offset p) {
          final o = p - origin;
          return '(${o.dx.toStringAsFixed(1)}, ${o.dy.toStringAsFixed(1)})';
        }

        box =
            '${s.width.toStringAsFixed(1)}x${s.height.toStringAsFixed(1)} '
            'at ${corners.take(3).map(at).join(' ')}; ';
        rect = _rectOf(object);
      }
      out.add(
        _Line(
          depth,
          w.runtimeType.toString(),
          box,
          _what(w, object),
          rect: rect,
          parts: {
            for (final MapEntry(:key, :value) in same.volatile.entries)
              if (value.drawnFor?.call(w) case final words?
                  when words.isNotEmpty)
                key: words,
          },
          allowed: [
            for (final MapEntry(:key, :value) in same.acrossTables.entries)
              if (value.part == w.runtimeType) key,
          ].firstOrNull,
        ),
      );
      e.visitChildren((child) => walk(child, depth + 1));
    }

    for (final root in roots) {
      walk(root, 0);
    }
    return out;
  }

  /// The tappable parts at rest, front first at their centres: a gesture
  /// detector that takes a tap or a long press and is reached there.
  List<_Target> _targets() {
    final roots = _roots;
    if (roots.isEmpty) return const [];
    final out = <_Target>[];
    final names = <String>{};
    void walk(Element e, bool excused, Type? kept) {
      final w = e.widget;
      final here =
          excused ||
          (across &&
              same.acrossTables.values.any((a) => a.part == w.runtimeType));
      final keptBy =
          kept ??
          (same.noHold.containsKey(w.runtimeType) ? w.runtimeType : null);
      final object = e.renderObject;
      if (!here &&
          w is RawGestureDetector &&
          w.gestures.keys.any(
            (t) => '$t'.contains('Tap') || '$t'.contains('LongPress'),
          ) &&
          object is RenderBox &&
          object.hasSize &&
          object.attached) {
        final centre = object.localToGlobal(object.size.center(Offset.zero));
        final hit = tester.hitTestOnBinding(centre);
        if (hit.path.any((entry) => entry.target == object)) {
          final taker = tapTakerAt(centre) ?? w;
          final name =
              '${taker.runtimeType} at (${centre.dx.toStringAsFixed(0)}, '
              '${centre.dy.toStringAsFixed(0)})';
          if (names.add(name)) out.add(_Target(name, centre, keptBy));
        }
      }
      e.visitChildren((child) => walk(child, here, keptBy));
    }

    for (final root in roots) {
      walk(root, false, null);
    }
    return out;
  }

  /// The whole screen's pixels, [_density] to a logical pixel, onto the
  /// last frame (a narrowed comparison takes none).
  void _capture() {
    if (same.under != null || _frames.isEmpty) return;
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer;
    if (layer is! OffsetLayer) return;
    final ratio = view.flutterView.devicePixelRatio;
    final last = _frames.last;
    last.image?.dispose();
    last.image = layer.toImageSync(
      Offset.zero & (view.size * ratio),
      pixelRatio: _density / ratio,
    );
  }

  /// Reads the pixels of every frame captured, all at once.
  Future<void> _develop(List<_Frame> frames) async {
    await tester.runAsync(
      () => Future.wait([
        for (final f in frames)
          if (f.image case final image?)
            image.toByteData().then((bytes) {
              f.pixels = _Tiles.of(bytes!, image.width, image.height);
              image.dispose();
              f.image = null;
            }),
      ]),
    );
  }
}
