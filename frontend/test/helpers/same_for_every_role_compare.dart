// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
part of 'same_for_every_role.dart';

// What a recorded frame says of each part, and the comparison of two phones'
// frames ([sameForEveryRole]).

/// What [w] (and the render object it made) draws or says, beyond its box.
String _what(Widget w, RenderObject? object) {
  final what = StringBuffer();
  if (object case RenderOpacity(:final opacity)) {
    what.write('fade ${opacity.toStringAsFixed(3)}; ');
  }
  if (object case RenderAnimatedOpacityMixin(:final opacity)) {
    what.write('fade ${opacity.value.toStringAsFixed(3)}; ');
  }
  if (object case RenderOffstage(:final offstage) when offstage) {
    what.write('offstage; ');
  }
  if (object?.debugSemantics case final node?) {
    final d = node.getSemanticsData();
    what.write(
      'heard "${d.label}" "${d.value}" "${d.hint}" "${d.tooltip}" '
      '"${d.increasedValue}" "${d.decreasedValue}" '
      'flags ${d.flagsCollection.toStrings()} actions '
      '${[for (final a in SemanticsAction.values)
        if (d.hasAction(a)) a.name]}; ',
    );
  }
  what.write(_drawnBy[w] ??= _drawn(w));
  return what.toString();
}

/// What [w] itself says it draws: once per widget (a widget never changes).
final _drawnBy = Expando<String>();

String _drawn(Widget w) {
  final what = StringBuffer();
  switch (w) {
    case RichText():
      what.write(
        'text "${w.text.toPlainText()}" ${w.textAlign} ${w.maxLines} '
        '${w.overflow} ${w.softWrap} ${w.textScaler}',
      );
      w.text.visitChildren((span) {
        if (span case TextSpan(:final style?)) what.write(' $style');
        return true;
      });
      what.write('; ');
    case Semantics(:final properties):
      what.write(
        'says "${properties.label}" "${properties.value}" '
        '"${properties.hint}" "${properties.tooltip}"; ',
      );
    case ArtPicture():
      what.write('art ${w.image.path} ${w.focus} ${w.decodeAt} ${w.inset}; ');
    case Image():
      what.write(
        'picture ${w.image} ${w.color} ${w.colorBlendMode} '
        '${w.opacity?.value} ${w.fit} ${w.alignment}; ',
      );
    case CustomPaint(:final painter, :final foregroundPainter):
      what.write(
        'paints ${painter.runtimeType} ${foregroundPainter.runtimeType}; ',
      );
    case DecoratedBox(:final decoration, :final position):
      what.write('$decoration $position; ');
    case ColoredBox(:final color):
      what.write('colour ${color.toARGB32().toRadixString(16)}; ');
    case ColorFiltered(:final colorFilter):
      what.write('filter $colorFilter; ');
    case ImageFiltered(:final imageFilter):
      what.write('filter $imageFilter; ');
    case BackdropFilter(:final filter, :final blendMode):
      what.write('backdrop $filter $blendMode; ');
    case ShaderMask(:final blendMode):
      what.write('mask $blendMode; ');
    case ClipPath(:final clipper):
      what.write('clip ${clipper.runtimeType}; ');
    case PhysicalModel():
      what.write(
        'model ${w.color} ${w.elevation} ${w.shadowColor} ${w.shape} '
        '${w.borderRadius}; ',
      );
    case PhysicalShape():
      what.write(
        'shape ${w.color} ${w.elevation} ${w.shadowColor} '
        '${w.clipper.runtimeType}; ',
      );
  }
  return what.toString();
}

/// A message to the platform, as said.
String _said(ByteData? message) {
  if (message == null) return '';
  for (final codec in const [JSONMethodCodec(), StandardMethodCodec()]) {
    try {
      final call = codec.decodeMethodCall(message);
      return '${call.method} ${call.arguments}';
    } on Object {
      // Not this codec.
    }
  }
  try {
    return '${const StandardMessageCodec().decodeMessage(message)}';
  } on Object {
    return utf8.decode(
      message.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes),
      allowMalformed: true,
    );
  }
}

/// [frames] with each one that draws, says and does what the one before it
/// did left out: what was seen, and when it changed.
List<_Frame> _merged(List<_Frame> frames) {
  final out = <_Frame>[];
  _Tiles? last;
  for (final f in frames) {
    f.pixels ??= last;
    last = f.pixels;
    if (out case [..., final before]
        when f.calls.isEmpty &&
            _sameLines(f.lines, before.lines) &&
            listEquals(f.pixels?.hashes, before.pixels?.hashes) &&
            '${f.words}' == '${before.words}') {
      continue;
    }
    out.add(f);
  }
  return out;
}

bool _sameLines(List<_Line> a, List<_Line> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i]) && a[i].raw != b[i].raw) return false;
  }
  return true;
}

/// What each widget that draws nothing itself is drawn by, for one frame:
/// each found from its child's (what `renderObject` does from the top for
/// every one).
final _drawnFrom = <Element, RenderObject?>{};

RenderObject? _objectOf(Element e) {
  if (e is RenderObjectElement) return e.renderObject;
  if (_drawnFrom.containsKey(e)) return _drawnFrom[e];
  // ignore: invalid_use_of_protected_member
  final child = e.renderObjectAttachingChild;
  return _drawnFrom[e] = child == null ? null : _objectOf(child);
}

/// Each box's place on the screen, for one frame.
final _rects = <RenderBox, Rect>{};

/// Where [object] is drawn on the screen, as the box around its corners.
Rect _rectOf(RenderBox object) => _rects[object] ??= _rectAround(object);

List<Offset> _corners(RenderBox object) {
  final s = object.size;
  return [
    for (final p in [
      Offset.zero,
      Offset(s.width, 0),
      Offset(0, s.height),
      Offset(s.width, s.height),
    ])
      _corner(object, p),
  ];
}

Rect _rectAround(RenderBox object) {
  final corners = _corners(object);
  return Rect.fromLTRB(
    corners.map((p) => p.dx).reduce(math.min),
    corners.map((p) => p.dy).reduce(math.min),
    corners.map((p) => p.dx).reduce(math.max),
    corners.map((p) => p.dy).reduce(math.max),
  );
}

/// Each render object's transform to the screen, for one frame: each built
/// from its parent's (what `getTransformTo(null)` does, once per object).
final _toScreen = <RenderObject, Matrix4>{};

Matrix4 _screenTransform(RenderObject object) {
  if (_toScreen[object] case final known?) return known;
  final parent = object.parent;
  // The view's own scale to device pixels is not taken (as there).
  if (parent == null || parent.parent == null) {
    return _toScreen[object] = Matrix4.identity();
  }
  final transform = _screenTransform(parent).clone();
  parent.applyPaintTransform(object, transform);
  return _toScreen[object] = transform;
}

Offset _corner(RenderObject? object, Offset p) => object is RenderBox
    ? MatrixUtils.transformPoint(_screenTransform(object), p)
    : Offset.zero;

extension on SameForEveryRole {
  /// Fails, naming the role, the frame and what differed, when [mine]
  /// (recorded under [role]) is not [base] (under [baseName]); or when a
  /// recording is void, the comparison saw nothing, or a Volatile matches
  /// nothing.
  void _expectSame(
    _Run mine,
    _Run base,
    String role,
    String baseName, {
    String after = '',
  }) {
    final state = after.isEmpty ? what : '$what, after $after';
    final problems = {
      for (final p in base.problems) '$baseName: $p',
      for (final p in mine.problems) '$role: $p',
    };
    if (problems.isNotEmpty) fail('$state: ${problems.join('; ')}');
    if (base.frames.every((f) => f.lines.first.kind == 'nothing')) {
      fail(
        '$state: no ${under?.part} in any frame of $baseName: nothing was '
        'compared',
      );
    }
    for (final key in volatile.keys) {
      bool used(_Frame f) => switch (f.words[key]) {
        final w? =>
          f.lines.any((l) => l.parts[key] == w || l.what.contains(w)) ||
              f.calls.any((c) => c.contains(w)),
        null => false,
      };
      if (!base.frames.any(used)) {
        fail(
          '$state: the Volatile "$key" is said or drawn in no frame of '
          '$baseName: take it off',
        );
      }
    }
    final words = <String, Set<String>>{};
    for (final f in [...mine.frames, ...base.frames]) {
      for (final MapEntry(:key, :value) in f.words.entries) {
        (words[key] ??= {}).add(value);
      }
    }
    final plain = _plainer(words);
    final (a, b) = (
      _seen(mine.frames, words, plain),
      _seen(base.frames, words, plain),
    );
    for (var i = 0; i < a.length && i < b.length; i++) {
      final at = 'frame $i (${b[i].at.inMilliseconds} ms)';
      if (!listEquals(a[i].lines, b[i].lines)) {
        _failLines(state, role, baseName, at, a[i].lines, b[i].lines, i);
      }
      if (_differing(a[i], b[i]) case final tile?) {
        _Line? inside;
        for (final l in a[i].frame.lines) {
          final r = l.rect;
          if (r == null || !r.contains(tile.center)) continue;
          if (inside == null || _area(r) <= _area(inside.rect!)) inside = l;
        }
        fail(
          '$state differs by role: $role against $baseName, $at: the pixels '
          'at $tile differ, inside ${inside?.kind ?? 'the screen'} (a paint '
          'the tree does not say: a painter\'s colour, a filter). Fix: $fix',
        );
      }
    }
    if (a.length != b.length) {
      final (longer, who) = a.length > b.length ? (a, role) : (b, baseName);
      final k = a.length < b.length ? a.length : b.length;
      final (now, before) = (longer[k], longer[k - 1]);
      final j = [
        for (var j = 0; j < now.lines.length; j++)
          if (j >= before.lines.length || now.lines[j] != before.lines[j]) j,
      ].skip(1).firstOrNull;
      fail(
        '$state differs by role: $role draws ${a.length} different frames, '
        '$baseName ${b.length}: $who goes on at ${now.at.inMilliseconds} ms '
        '(${j == null ? 'its pixels at ${_differing(now, before)}' : now.lines[j]}): '
        'a motion that goes on, or stops, for one of them. Fix: $fix',
      );
    }
  }

  /// [frames] as compared ([_render]), each one that shows what the one
  /// before it showed left out: what was seen, and when it changed.
  List<_Seen> _seen(
    List<_Frame> frames,
    Map<String, Set<String>> words,
    String Function(String) plain,
  ) {
    final out = <_Seen>[];
    for (final f in frames) {
      final (lines, masks) = _render(f, words, plain);
      final seen = _Seen(f, lines, masks);
      if (out case [..., final before]
          when listEquals(lines.sublist(1), before.lines.sublist(1)) &&
              (f.pixels == null) == (before.frame.pixels == null) &&
              _differing(seen, before) == null) {
        continue;
      }
      out.add(seen);
    }
    return out;
  }

  /// A text with every Volatile's [words] written as its name: each text
  /// once in a comparison (most lines are the same from frame to frame).
  String Function(String) _plainer(Map<String, Set<String>> words) {
    final swaps = [
      for (final MapEntry(:key, :value) in words.entries)
        for (final w in value) (w, '<$key>'),
    ]..sort((x, y) => y.$1.length.compareTo(x.$1.length));
    final id = RegExp('#[0-9a-f]{5}');
    final known = <String, String>{};
    return (s) => known[s] ??= swaps
        .fold(s, (out, to) => out.replaceAll(to.$1, to.$2))
        .replaceAll(id, '#');
  }

  /// Every tappable part a kept hold or tap names is there.
  void _expectKept(List<_Target> targets) {
    for (final (gesture, kinds) in [
      ('hold', noHold.keys),
      ('tap', noTap.keys),
    ]) {
      for (final kind in kinds) {
        if (!targets.any((t) => t.within.contains(kind))) {
          fail(
            '$what: the kept $gesture on $kind matches no tappable part: '
            'take it off',
          );
        }
      }
    }
  }

  /// [f] as compared: each line `depth|kind|box; what` with every Volatile's
  /// [words] written as its name; a part drawn for them by kind alone, its
  /// insides in a set at the end; then the platform calls. With the pixels
  /// that draw a Volatile inside its part ([Volatile.shownBy], else a text
  /// or picture holding its words), each with all it draws below it.
  (List<String>, List<Rect>) _render(
    _Frame f,
    Map<String, Set<String>> words,
    String Function(String) plain,
  ) {
    bool draws(_Line l, String key) => switch (volatile[key]!.shownBy) {
      null => switch (l.ink) {
        final ink? => words[key]?.any(ink.contains) ?? false,
        null => false,
      },
      _ => l.shows.contains(key),
    };

    final out = ['when|${f.at.inMilliseconds} ms'];
    final masks = <Rect>[];
    final set = <String>[];
    StringBuffer? part;
    String? partKey;
    var below = -1;
    var masked = -1;
    void mask(_Line l, String key) {
      if (masked >= 0 && l.depth <= masked) masked = -1;
      if (masked < 0 && draws(l, key)) masked = l.depth;
      if (masked >= 0) {
        if (l.rect case final r?) masks.add(l.cast.inflateRect(r));
      }
    }

    for (final l in f.lines) {
      if (below >= 0 && l.depth > below) {
        part?.write(' / ${l.depth - below}|${l.kind}|${plain(l.what)}');
        mask(l, partKey!);
        continue;
      }
      if (part != null) set.add('$part');
      part = null;
      partKey = null;
      below = -1;
      masked = -1;
      final key = [
        for (final MapEntry(:key, :value) in l.parts.entries)
          if (words[key]?.contains(value) ?? false) key,
      ].firstOrNull;
      if (key != null) {
        out.add('${l.depth}|${l.kind}|<$key>');
        part = StringBuffer('<$key> ${l.kind}|${plain(l.what)}');
        partKey = key;
        below = l.depth;
        mask(l, key);
        continue;
      }
      out.add('${l.depth}|${l.kind}|${l.box}${plain(l.what)}');
    }
    if (part != null) set.add('$part');
    set.sort();
    return (
      [
        ...out,
        for (final s in set) 'set|$s',
        for (final c in f.calls) 'call|${plain(c)}',
      ],
      masks,
    );
  }

  Never _failLines(
    String state,
    String role,
    String baseName,
    String at,
    List<String> a,
    List<String> b,
    int frame,
  ) {
    String line(List<String> f, int j) =>
        j < f.length ? f[j].split('|').skip(1).join(': ') : '(nothing more)';
    final lines = [
      for (var j = 0; j < a.length || j < b.length; j++)
        if (j >= a.length || j >= b.length || a[j] != b[j]) j,
    ];
    fail(
      '$state differs by role: $role against $baseName, $at '
      '(${a.length} lines against ${b.length}):\n'
      '${[for (final j in lines.take(3)) '  under ${_path(b.length > j ? b : a, j)}:\n'
            '    $role: ${line(a, j)}\n'
            '    $baseName: ${line(b, j)}\n'].join()}'
      'Fix: $fix',
    );
  }
}

double _area(Rect r) => r.width * r.height;

/// A frame as compared: its lines and the pixels that draw its Volatiles.
class _Seen {
  const _Seen(this.frame, this.lines, this.masks);

  final _Frame frame;
  final List<String> lines;
  final List<Rect> masks;
  Duration get at => frame.at;
}

/// The first tile [a] and [b] draw differently outside what either hides.
Rect? _differing(_Seen a, _Seen b) {
  final (pa, pb) = (a.frame.pixels, b.frame.pixels);
  if (pa == null || pb == null || pa.hashes.length != pb.hashes.length) {
    return null;
  }
  for (var t = 0; t < pa.hashes.length; t++) {
    if (pa.hashes[t] == pb.hashes[t]) continue;
    final tile = pa.tile(t);
    if (![...a.masks, ...b.masks].any((m) => m.overlaps(tile))) return tile;
  }
  return null;
}

/// The kinds above line [at] of [frame], from the top.
String _path(List<String> frame, int at) {
  int? depthOf(String l) => int.tryParse(l.split('|')[0]);
  final start = at < frame.length ? depthOf(frame[at]) : null;
  if (start == null) {
    return at < frame.length ? frame[at].split('|')[0] : 'the frame\'s end';
  }
  final path = <String>[];
  var depth = start;
  for (var k = at - 1; k >= 0 && depth > 0; k--) {
    final d = depthOf(frame[k]);
    if (d != null && d < depth) {
      path.insert(0, frame[k].split('|')[1]);
      depth = d;
    }
  }
  return [
    ...path.take(2),
    if (path.length > 6) '...',
    ...path.skip(path.length > 6 ? path.length - 4 : 2),
  ].join(' > ');
}
