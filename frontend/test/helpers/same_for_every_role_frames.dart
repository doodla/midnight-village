// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
part of 'same_for_every_role.dart';

// The recorder of [sameForEveryRole]: every frame drawn, from the pump's
// first, as the tree's parts (kind, box, fade, words and their whole style,
// paint, what a screen reader has: flags and actions too), every message the
// app sends the platform in it (a buzz, a sound, an announcement), the system
// bars' style, and its pixels in tiles, until the screen is at rest by the
// rest rule, then once more a [restWindow] later.

const _frameStep = Duration(milliseconds: 16);

/// The step to rest: every other frame a phone draws (a motion is seen at
/// 30 a second; a difference drawn for one 16 ms frame alone may fall
/// between). The pump's first frame and the finger's are each recorded.
const _restStep = Duration(milliseconds: 32);

/// The step after an opening's time in one frame: what that set going
/// (an entrance after an entrance) plays out in a few.
const _catchUp = Duration(milliseconds: 250);

/// How long the gestures' hold stays down: past a long press and a reveal.
const _holdFor = Duration(seconds: 1);

/// Pixels per logical pixel in the backstop: a one-pixel dot, an 8% hairline
/// and a 0.96 fade are all still seen at this.
const _density = 0.25;

/// Platform channels whose messages are not compared, each with why.
const _unheard = {
  'flutter/assets':
      'the art loading, cached from one phone to the next (what it draws is '
      'compared)',
};

/// A platform message sent only when it changes what the last one in this
/// test run set, so whether a phone sends it depends on the test before:
/// what it sets is recorded on every frame instead.
const _setsOnlyChanges = 'SystemChrome.setSystemUIOverlayStyle';

/// A gesture of the standard set on the [at]th tappable part.
class _Gesture {
  const _Gesture(this.at, this.name, {required this.hold});

  final int at;
  final String name;
  final bool hold;

  String get said => '${hold ? 'a hold' : 'a short tap'} on $name';
}

/// A tappable part: the app's part that takes the tap ([kind]), as it is
/// named and where; [within] the kinds it stands in that keep it from being
/// held or tapped; [holds] whether a hold on it is more than its tap; [taps]
/// whether the set taps it.
class _Target {
  const _Target(
    this.name,
    this.kind,
    this.centre, {
    required this.within,
    required this.holds,
    required this.taps,
  });

  final String name;
  final String kind;
  final Offset centre;
  final Set<Type> within;
  final bool holds;
  final bool taps;
}

/// One element of a frame, as recorded (words not yet written as names).
class _Line {
  _Line(
    this.depth,
    this.kind,
    this.box,
    this.what, {
    this.rect,
    this.says = const _Says(),
    this.cast = EdgeInsets.zero,
  });

  final int depth;
  final String kind;
  final String box;
  final String what;

  /// Where it is on the screen (for the pixels it covers).
  final Rect? rect;

  /// What its widget alone says.
  final _Says says;
  Map<String, String> get parts => says.parts;
  String? get ink => says.ink;
  Set<String> get shows => says.shows;

  /// How far past [rect] it paints, for the Volatiles it shows
  /// ([Volatile.cast]).
  final EdgeInsets cast;

  late final String raw = '$depth|$kind|$box$what|$parts';
}

/// What a widget alone says of its part: read once (a widget never changes).
class _Says {
  const _Says({this.parts = const {}, this.ink, this.shows = const {}});

  /// Per Volatile, the words this part is drawn for.
  final Map<String, String> parts;

  /// The words or the picture's path it draws itself (a text, a picture).
  final String? ink;

  /// The Volatiles whose [Volatile.shownBy] names it.
  final Set<String> shows;
}

/// A box's four corners on the screen, as written and as a rect.
typedef _Placed = ({
  Size size,
  Offset origin,
  List<Offset> corners,
  String box,
  Rect rect,
});

/// A frame's pixels, in tiles [size] of its pixels wide, each a hash.
class _Tiles {
  _Tiles(this.columns, this.hashes);

  static const size = 4;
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
}

/// What one phone did: its frames, its tappable parts at rest (the opening's
/// only), how many steps it took to come to rest, and what made its
/// recording void.
class _Run {
  _Run(this.frames, this.targets, this.settled, this.problems);

  final List<_Frame> frames;
  final List<_Target> targets;
  final int settled;
  final List<String> problems;
}

class _Recorder {
  _Recorder(this.tester, this.same);

  final WidgetTester tester;
  final SameForEveryRole same;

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
      final said = _said(message);
      if (_recording &&
          !_unheard.containsKey(channel) &&
          !said.startsWith(_setsOnlyChanges)) {
        // A screen reader's node numbers count up from one pump to the next.
        _calls.add('$channel $said'.replaceAll(RegExp(r'nodeId: \d+'), ''));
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
  /// gesture on the state at rest to rest again (the state brought to rest
  /// by the [settled] steps its opening took, unwatched). A run in which a
  /// picture was still loading is run again once it has loaded: a phone that
  /// has its pictures draws each in the frame it is built, not when a decode
  /// ends.
  Future<_Run> run(
    String role,
    PumpRole pump, {
    void Function(Duration at)? everyFrame,
    _Gesture? gesture,
    int? settled,
  }) async {
    for (var attempt = 1; ; attempt++) {
      final run = await _once(role, pump, everyFrame, gesture, settled);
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
    int? settled,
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
    final steps = gesture != null && settled != null
        ? await _plainSteps(settled, everyFrame)
        : await _toRest(everyFrame);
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
        await _toRest(everyFrame);
      }
    }
    _recording = false;
    if (_frames.isNotEmpty) _frames.last.calls.addAll(_calls);
    if (_cold) await _drainPictures();
    await close();
    await _develop(_frames);
    return _Run(_merged(_frames), gesture == null ? targets : const [], steps, [
      ..._problems,
    ]);
  }

  /// Every picture the app is decoding, and those it decodes ahead one by
  /// one after them (a frame each), in, the app still open: the next run
  /// has them all, not one more each time.
  Future<void> _drainPictures() async {
    for (var i = 0, idle = 0; i < 400 && idle < 10; i++) {
      idle = imageCache.pendingImageCount == 0 ? idle + 1 : 0;
      await tester.runAsync(() async {
        for (var j = 0; j < 200 && imageCache.pendingImageCount > 0; j++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        // What the next one waits on first (its key read from the bundle).
        await Future<void>.delayed(const Duration(milliseconds: 5));
      });
      await tester.pump();
    }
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

  /// To rest, then a [restWindow] on in one step (whatever a timer does
  /// later, a nudge after a while), and to rest again: the steps the first
  /// rest took.
  Future<int> _toRest(void Function(Duration at)? everyFrame) async {
    final steps = await _untilRest(everyFrame);
    final frames = _frames.length;
    await _step(restWindow);
    everyFrame?.call(restWindow);
    if (_frames.length > frames || tester.binding.hasScheduledFrame) {
      await _untilRest(everyFrame);
    }
    if (same.under != null && _recording) {
      // Its last frame may have come with what leaves still up: the screen
      // at rest without it.
      _frameBody();
      _capture();
    }
    return steps;
  }

  /// The time [steps] took in the opening, in one frame, then the frames
  /// what it set going asks for, nothing recorded: the opening's rest again
  /// (its motion ended as it ended there), not watched a second time.
  Future<int> _plainSteps(
    int steps,
    void Function(Duration at)? everyFrame,
  ) async {
    await tester.pump(_restStep * steps);
    for (var i = 0; i < 4 && tester.binding.hasScheduledFrame; i++) {
      await tester.pump(_catchUp);
    }
    everyFrame?.call(_restStep * steps);
    return steps;
  }

  /// Steps of a frame until the screen has been at rest for [quietAtRest]:
  /// how many.
  Future<int> _untilRest(void Function(Duration at)? everyFrame) async {
    var quiet = Duration.zero;
    var steps = 0;
    for (var t = Duration.zero; quiet < quietAtRest; t += _restStep) {
      if (t >= settleAtMost) {
        _problems.add(
          'it never came to rest in ${settleAtMost.inSeconds} s, so the '
          'comparison would stop at a length of its own',
        );
        return steps;
      }
      final atRest = await _step(_restStep);
      steps++;
      everyFrame?.call(t);
      quiet = atRest ? quiet + _restStep : Duration.zero;
    }
    return steps;
  }

  /// One step ([by], a frame's unless said); its frame, if it changed
  /// anything or said anything to the platform, recorded (a frame that
  /// changed nothing draws what the one before it drew).
  Future<bool> _step([Duration by = _frameStep]) async {
    _inStep = true;
    _drawn = false;
    final ({bool atRest, bool painted, bool changed}) step;
    try {
      step = await stepAtRest(tester, by);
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
    _frames.add(
      _Frame(
        _now.difference(_start),
        [
          ..._lines(),
          // ignore: invalid_use_of_visible_for_testing_member
          _Line(0, 'system bars', '', '${SystemChrome.latestStyle}'),
        ],
        [..._calls],
        words,
      ),
    );
    _calls.clear();
  }

  List<Element> get _roots => switch (same.under) {
    final n? => find.byType(n.part).evaluate().toList(),
    null => [tester.binding.rootElement!],
  };

  /// The line each part last had: a part that is as it was keeps it, so it
  /// is written, and compared, once.
  final _lastLine = Expando<_Line>();
  final _says = Expando<_Says>();
  final _places = Expando<_Placed>();

  _Says _saysOf(Widget w) => _Says(
    parts: {
      for (final MapEntry(:key, :value) in same.volatile.entries)
        if (value.drawnFor?.call(w) case final words? when words.isNotEmpty)
          key: words,
    },
    ink: switch (w) {
      RichText() => w.text.toPlainText(),
      ArtPicture() => w.image.path,
      _ => null,
    },
    shows: {
      for (final MapEntry(:key, :value) in same.volatile.entries)
        if (value.shownBy?.call(w) ?? false) key,
    },
  );

  /// Where [object] is, written from [origin]: anew only when it moved.
  _Placed _placed(RenderBox object, Offset origin) {
    final s = object.size;
    final corners = _corners(object);
    if (_places[object] case final was?
        when was.size == s &&
            was.origin == origin &&
            listEquals(was.corners, corners)) {
      return was;
    }
    String at(Offset p) {
      final o = p - origin;
      return '(${o.dx.toStringAsFixed(1)}, ${o.dy.toStringAsFixed(1)})';
    }

    return _places[object] = (
      size: s,
      origin: origin,
      corners: corners,
      box:
          '${s.width.toStringAsFixed(1)}x${s.height.toStringAsFixed(1)} '
          'at ${corners.take(3).map(at).join(' ')}; ',
      rect: _rectOf(object),
    );
  }

  List<_Line> _lines() {
    _toScreen.clear();
    _rects.clear();
    _drawnFrom.clear();
    final roots = _roots;
    if (roots.isEmpty) return [_Line(0, 'nothing', '', '')];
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
        if (_objectOf(e) case final RenderBox made
            when made.hasSize && made.attached) {
          rect = _rectOf(made);
        }
      }
      if (object is RenderBox && object.hasSize && object.attached) {
        final placed = _placed(object, origin);
        box = placed.box;
        rect = placed.rect;
      }
      final what = _what(w, object);
      final says = _says[w] ??= _saysOf(w);
      final cast = says.shows.isEmpty
          ? EdgeInsets.zero
          : [
              for (final key in says.shows) ?same.volatile[key]!.cast?.call(e),
            ].fold(EdgeInsets.zero, _wider);
      final before = _lastLine[e];
      if (before != null &&
          identical(before.says, says) &&
          before.depth == depth &&
          before.box == box &&
          before.rect == rect &&
          before.cast == cast &&
          before.what == what) {
        out.add(before);
      } else {
        out.add(
          _lastLine[e] = _Line(
            depth,
            typeName(w.runtimeType),
            box,
            what,
            rect: rect,
            says: says,
            cast: cast,
          ),
        );
      }
      e.visitChildren((child) => walk(child, depth + 1));
    }

    for (final root in roots) {
      walk(root, 0);
    }
    return out;
  }

  /// The tappable parts at rest, front first at their centres: a gesture
  /// detector that takes a tap or a long press and is reached there, the
  /// outermost of those at one place.
  List<_Target> _targets() {
    final roots = _roots;
    if (roots.isEmpty) return const [];
    final out = <_Target>[];
    final places = <String>{};
    void walk(Element e, Widget? parent, Set<Type> kept) {
      final w = e.widget;
      final type = w.runtimeType;
      final within =
          same.noHold.containsKey(type) || same.noTap.containsKey(type)
          ? {...kept, type}
          : kept;
      final object = e.renderObject;
      if (w is RawGestureDetector &&
          w.gestures.keys.any(
            (t) => '$t'.contains('Tap') || '$t'.contains('LongPress'),
          ) &&
          object is RenderBox &&
          object.hasSize &&
          object.attached) {
        final centre = object.localToGlobal(object.size.center(Offset.zero));
        final hit = tester.hitTestOnBinding(centre);
        if (hit.path.any((entry) => entry.target == object)) {
          final place =
              '(${centre.dx.toStringAsFixed(0)}, '
              '${centre.dy.toStringAsFixed(0)})';
          final (kind, label) = _partOf(e);
          final name = '$kind${label == null ? '' : ' "$label"'} at $place';
          if (places.add(place)) {
            out.add(
              _Target(
                name,
                kind,
                centre,
                within: within,
                holds:
                    !within.any(same.noHold.containsKey) &&
                    _holdIsMore(w, parent),
                taps: !within.any(same.noTap.containsKey),
              ),
            );
          }
        }
      }
      e.visitChildren((child) => walk(child, w, within));
    }

    for (final root in roots) {
      walk(root, null, const {});
    }
    return out;
  }

  /// The app's own part [detector] stands in (the nearest of the app's
  /// widgets but its feel's), and what a screen reader calls it.
  (String, String?) _partOf(Element detector) {
    String? kind;
    String? label;
    void look(Element e) {
      final w = e.widget;
      if (label == null &&
          w is Semantics &&
          (w.properties.label?.isNotEmpty ?? false)) {
        label = w.properties.label;
      }
      if (kind == null && _appParts.contains('${w.runtimeType}')) {
        kind = '${w.runtimeType}';
      }
    }

    look(detector);
    detector.visitAncestorElements((e) {
      look(e);
      return kind == null || label == null;
    });
    return (kind ?? '${detector.widget.runtimeType}', label);
  }

  /// Whether a hold on [detector] does more than its tap: a long press it
  /// answers with anything but the tap's own callback.
  static bool _holdIsMore(RawGestureDetector detector, Widget? parent) {
    if (!detector.gestures.keys.any((t) => '$t'.contains('LongPress'))) {
      return false;
    }
    if (parent is! GestureDetector) return true;
    final others = [
      parent.onLongPressDown,
      parent.onLongPressCancel,
      parent.onLongPressStart,
      parent.onLongPressMoveUpdate,
      parent.onLongPressUp,
      parent.onLongPressEnd,
    ];
    return others.any((c) => c != null) ||
        (parent.onLongPress != null && parent.onLongPress != parent.onTap);
  }

  /// The whole screen's pixels, [_density] to a logical pixel, onto the
  /// last frame (a narrowed comparison's once what leaves is gone).
  void _capture() {
    if (_frames.isEmpty) return;
    if (same.under case final n?
        when find.byType(n.leaving).evaluate().isNotEmpty) {
      return;
    }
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

/// The names of the app's own widgets, but those of its feel (a press's
/// plumbing): what a tapped part is named by.
final _appParts = {
  for (final f in libFiles(
    allowed: const {
      'lib/design_system/feel/':
          'how a press feels, the plumbing around a part, not a part',
    },
  ))
    for (final m in RegExp(
      r'^(?:final |base |sealed |abstract )*class ([A-Z]\w*)',
      multiLine: true,
    ).allMatches(f.text))
      m.group(1)!,
};

/// The larger of [a] and [b] on each side.
EdgeInsets _wider(EdgeInsets a, EdgeInsets b) => EdgeInsets.fromLTRB(
  math.max(a.left, b.left),
  math.max(a.top, b.top),
  math.max(a.right, b.right),
  math.max(a.bottom, b.bottom),
);
