// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/cut_title.dart';
import 'package:midnight_village/design_system/primitives/until_touched.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart'
    show RenderRevealPaint;

// Nothing that is on the screen moves unless it is the thing being touched
// (the owner, 28 November 2026, on 01 in Chrome on a Pixel: "when I tap, the
// name field also drops" and "things jump when the page loads and settles").
// Two rules, which the screen sweep holds every catalogue state to
// (sweep_run.dart):
// - [touchProblems]: a finger down anywhere presses at most one part, the one
//   under it, never a text field, and moves no other part on the screen in
//   the frames it is down; and a finger on anything that takes a tap or a
//   hold presses it, its own part and no other (feel.md, principle 1),
//   whatever the part is called. The browser's own move is played: a touch
//   outside a focused field takes the focus away on the down (Flutter on
//   the web).
// - [openingProblems]: from the first frame a state draws to its settled
//   one, as its data, pictures and focus arrive, no part already drawn is
//   laid out anywhere else or at another size. A part may appear late or
//   fade in where it stands; it may not push what is there. A landmark (a
//   scene picture as wide as the screen, the cut title) is matched by what it
//   is, not by its render object, so a swap from one screen to the next (the
//   opening wait to 01, by a cut or a crossfade) is judged too: it stays
//   where it was first drawn.
// What it cannot catch: a motion drawn by a transform (a screen's own
// arrival is not a layout; the card turn's own continuity test holds those),
// a phone size outside `sweepSizes`, and a `Pressable` whose press draws
// nothing (a press is read from its layer, not from pixels).

/// The parts a player sees: words, a field's text, every paper piece and
/// the landmarks ([_landmarks]).
bool _isPart(RenderObject r, Map<RenderBox, String> landmarks) =>
    r is RenderParagraph ||
    r is RenderEditable ||
    landmarks.containsKey(r) ||
    (r is RenderBox && r.debugCreator is DebugCreator && _paper(r));

/// The parts matched by what they are, not by their render object: a scene
/// picture as wide as the screen (by its file) and the cut title.
Map<RenderBox, String> _landmarks(WidgetTester tester) {
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  final out = <RenderBox, String>{};
  void visit(Element e) {
    final w = e.widget;
    final r = e.renderObject;
    if (r is RenderBox && r.hasSize) {
      if (w is ArtPicture && r.size.width >= width - 0.5) {
        out[r] = _named[r] = 'the picture ${w.image.path}';
      } else if (CutTitle.letterSizeOf(r) != null) {
        out[r] = _named[r] = 'the cut title';
      }
    }
    e.visitChildren(visit);
  }

  tester.binding.rootElement?.visitChildren(visit);
  return out;
}

bool _paper(RenderBox r) =>
    (r.debugCreator! as DebugCreator).element.widget.runtimeType.toString() ==
    'TiltedPaper';

/// The landmarks' names, by render object.
final _named = Expando<String>('landmark');

/// A part's words, to name it in a problem.
String describePart(RenderObject r) {
  if (_named[r] case final name?) return name;
  if (r is RenderParagraph) return 'the words "${r.text.toPlainText()}"';
  if (r is RenderEditable) {
    return 'the text field "${r.text?.toPlainText() ?? ''}"';
  }
  final words = <String>[];
  void visit(RenderObject c) {
    if (c is RenderParagraph) words.add(c.text.toPlainText());
    if (c is RenderEditable) words.add('a text field');
    if (words.length < 2) c.visitChildren(visit);
  }

  r.visitChildren(visit);
  return 'the paper ${words.isEmpty ? '(no words)' : '"${words.join(' / ')}"'}';
}

/// Every part on screen and its rect: [layout] leaves out the paint-only
/// transforms (an arrival's slide, a press's sink) and keeps where layout put
/// it; else where it is drawn.
Map<RenderBox, Rect> _parts(WidgetTester tester, {required bool layout}) {
  final screen = Offset.zero & tester.view.physicalSize;
  final landmarks = _landmarks(tester);
  final out = <RenderBox, Rect>{};
  void visit(RenderObject r, bool shown) {
    if (shown && r is RenderBox && r.hasSize && _isPart(r, landmarks)) {
      final rect = layout ? _layoutRect(r) : _drawnRect(r);
      if (rect.overlaps(screen) && !rect.isEmpty) out[r] = rect;
    }
    r.visitChildren((c) => visit(c, shown && r.paintsChild(c)));
  }

  final root = tester.binding.rootElement?.renderObject;
  if (root != null) visit(root, true);
  return out;
}

Rect _drawnRect(RenderBox r) =>
    MatrixUtils.transformRect(r.getTransformTo(null), Offset.zero & r.size);

Rect _layoutRect(RenderBox box) =>
    MatrixUtils.transformRect(_chain(box), Offset.zero & box.size);

/// The paint transforms from [box] to the screen, without the paint-only
/// ones (a transform, a slide, a press's sink, the end board's reveal).
Matrix4 _chain(RenderBox box) {
  final steps = <Matrix4>[];
  RenderObject child = box;
  var parent = box.parent;
  while (parent != null) {
    if (parent is! RenderTransform &&
        parent is! RenderFractionalTranslation &&
        parent is! RenderPressSink &&
        parent is! RenderRevealPaint) {
      final step = Matrix4.identity();
      parent.applyPaintTransform(child, step);
      steps.add(step);
    }
    child = parent;
    parent = parent.parent;
  }
  final m = Matrix4.identity();
  for (final step in steps.reversed) {
    m.multiply(step);
  }
  return m;
}

bool _moved(Rect a, Rect b) =>
    (a.topLeft - b.topLeft).distance > 0.5 ||
    (a.size.width - b.size.width).abs() > 0.5 ||
    (a.size.height - b.size.height).abs() > 0.5;

String _at(Rect r) =>
    '(${r.left.toStringAsFixed(0)}, ${r.top.toStringAsFixed(0)}) '
    '${r.width.toStringAsFixed(0)}x${r.height.toStringAsFixed(0)}';

/// The presses showing now.
List<RenderPressLayer> _pressed(WidgetTester tester) {
  final out = <RenderPressLayer>[];
  void visit(RenderObject r) {
    if (r is RenderPressLayer && r.isRepaintBoundary) out.add(r);
    r.visitChildren(visit);
  }

  final root = tester.binding.rootElement?.renderObject;
  if (root != null) visit(root);
  return out;
}

/// Down for its answer, whoever touches what (`Pressable.held`): no finger's
/// press.
bool _held(RenderPressLayer press) =>
    (press.debugCreator! as DebugCreator).element
        .findAncestorWidgetOfExactType<Pressable>()
        ?.held ??
    false;

bool _inside(RenderObject r, RenderObject? of) {
  for (RenderObject? p = r; p != null; p = p.parent) {
    if (identical(p, of)) return true;
  }
  return false;
}

bool _holdsField(RenderObject r) {
  var found = false;
  void visit(RenderObject c) {
    if (c is RenderEditable) found = true;
    if (!found) c.visitChildren(visit);
  }

  visit(r);
  return found;
}

/// What a finger down presses and moves on the state on screen, touched at
/// the middle of every part that presses and of every text field, and on
/// the bare ground: the problems, one line each.
Future<List<String>> touchProblems(WidgetTester tester) async {
  Future<void> frames() async {
    for (var i = 0; i < 6; i++) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  final screen = Offset.zero & tester.view.physicalSize;
  Offset? middle(RenderBox r) {
    final c = _drawnRect(r).center;
    return screen.contains(c) ? c : null;
  }

  final points = <(Offset, String)>[
    for (final p in _presses(tester))
      if (middle(p) case final c?) (c, describePart(p)),
    for (final f in _parts(
      tester,
      layout: false,
    ).keys.whereType<RenderEditable>())
      if (middle(f) case final c?) (c, describePart(f)),
    (Offset(4, screen.height / 2), 'the bare edge of the screen'),
  ];
  final problems = <String>[];
  // The last built first: what lies open over the screen (08's sounds) goes
  // away at a touch beside it, so its own parts are asked before that.
  for (final (point, what, taker) in _takers(tester, screen).reversed) {
    final before = _pressed(tester).toSet();
    final gesture = await tester.startGesture(point);
    await frames();
    final pressed = _pressed(tester).where((p) => !before.contains(p));
    // Its own part: a press drawn round the detector or inside it.
    final box = taker.renderObject!;
    final own = pressed.where((p) => _inside(p, box) || _inside(box, p));
    if (own.isEmpty) {
      final shows = pressed.isEmpty
          ? 'shows no press'
          : 'presses ${describePart(pressed.first)} instead';
      problems.add(
        'a touch on $what takes a tap or a hold and $shows. '
        'Fix: draw it through its own `Pressable` '
        '(lib/design_system/feel/press.dart)',
      );
    }
    await gesture.cancel();
    await tester.pump(const Duration(milliseconds: 500));
  }
  for (final (point, what) in points) {
    // What moves by itself in as many frames (a clock, a breath, a
    // cursor) is not the finger's doing.
    final before = _parts(tester, layout: false);
    await frames();
    final still = _parts(tester, layout: false);
    final own = {
      for (final MapEntry(:key, :value) in still.entries)
        if (before[key] case final b? when _moved(b, value)) key,
    };
    final gesture = await tester.startGesture(point);
    final focused = FocusManager.instance.primaryFocus?.context;
    final inField =
        focused != null &&
        focused.findRenderObject() is RenderBox &&
        _drawnRect(focused.findRenderObject()! as RenderBox).contains(point);
    final inText =
        focused?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (inText && !inField) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    await frames();
    final down = [
      for (final p in _pressed(tester))
        if (!_held(p)) p,
    ];
    final after = _parts(tester, layout: false);
    if (down.length > 1) {
      problems.add('a touch on $what presses ${down.length} parts at once');
    }
    final press = down.isEmpty ? null : down.first;
    if (press != null && _holdsField(press)) {
      problems.add(
        'a touch on $what presses a text field (${describePart(press)})',
      );
    }
    if (press != null &&
        !_drawnRect(press).inflate(kTouchSlop).contains(point)) {
      problems.add(
        'a touch on $what presses ${describePart(press)}, not under it',
      );
    }
    for (final MapEntry(key: part, value: was) in still.entries) {
      final now = after[part];
      if (now == null || own.contains(part) || !_moved(was, now)) continue;
      final touched = press != null && _inside(part, press);
      if (touched && !_holdsField(press)) continue;
      problems.add(
        'a touch on $what moves ${describePart(part)} from ${_at(was)} to '
        '${_at(now)}: only the part under the finger answers a touch',
      );
    }
    await gesture.cancel();
    await tester.pump(const Duration(milliseconds: 500));
  }
  return problems.toSet().toList();
}

/// Whether [widget] takes a tap or a hold: a detector with a recognizer that
/// is one by what it is (its class, whatever its name).
bool takesTapOrHold(Widget widget) =>
    widget is RawGestureDetector &&
    widget.gestures.entries.any(
      (g) => _tapsOrHolds.putIfAbsent(g.key, () {
        final recognizer = g.value.constructor();
        final takes =
            recognizer is BaseTapGestureRecognizer ||
            recognizer is BaseTapAndDragGestureRecognizer ||
            recognizer is LongPressGestureRecognizer ||
            recognizer is DoubleTapGestureRecognizer ||
            recognizer is MultiTapGestureRecognizer ||
            recognizer is SerialTapGestureRecognizer;
        recognizer.dispose();
        return takes;
      }),
    );

final _tapsOrHolds = <Type, bool>{};

/// The detector a finger at [point] reaches first that takes a tap or a
/// hold: the nearest one round the frontmost thing hit.
Element? _frontTaker(Offset point) {
  final result = HitTestResult();
  RendererBinding.instance.hitTestInView(result, point, 0);
  for (final entry in result.path) {
    final target = entry.target;
    if (target is! RenderObject) continue;
    final creator = target.debugCreator;
    if (creator is! DebugCreator) continue;
    Element? found = takesTapOrHold(creator.element.widget)
        ? creator.element
        : null;
    if (found == null) {
      creator.element.visitAncestorElements((e) {
        if (takesTapOrHold(e.widget)) found = e;
        return found == null;
      });
    }
    if (found != null) return found;
  }
  return null;
}

/// Where on a box a finger is tried: its middle, then nearer its edges.
const _tries = [
  (0.5, 0.5),
  (0.5, 0.12),
  (0.12, 0.5),
  (0.88, 0.5),
  (0.5, 0.88),
  (0.12, 0.12),
  (0.88, 0.12),
  (0.12, 0.88),
  (0.88, 0.88),
];

/// Every detector shown that takes a tap or a hold ([tapTakers]), at a point
/// where it is the first a finger reaches, and its name.
List<(Offset, String, Element)> _takers(WidgetTester tester, Rect screen) {
  final out = <(Offset, String, Element)>[];
  for (final e in tapTakers(tester)) {
    final box = e.renderObject! as RenderBox;
    final rect = _drawnRect(box);
    for (final (x, y) in _tries) {
      final point = Offset(
        rect.left + rect.width * x,
        rect.top + rect.height * y,
      );
      if (!screen.contains(point) || _frontTaker(point) != e) continue;
      final at =
          '(${point.dx.toStringAsFixed(0)}, '
          '${point.dy.toStringAsFixed(0)})';
      out.add((point, '${partOf(e)} (${describePart(box)}) at $at', e));
      break;
    }
  }
  return out;
}

/// Every detector built that takes a tap or a hold, wherever it lies (under
/// another part, at the screen's edge, scrolled out of view), in the tree's
/// order: what the press check ([touchProblems]) and the sweep's reach rule
/// (`reachProblems`, screen_sweep.dart) ask. Left out: a text field and its
/// handles (they never press, and the field's height is `SkinField`'s; named
/// with its size in `reachLeftOut`, reach_not_yet.dart), a
/// layer whose touch only puts something away (a sheet's [ModalBarrier], the
/// kit's [UntilTouched]), what no finger can reach (not painted, or under an
/// [IgnorePointer]), and the page itself: a detector as wide as the screen and
/// over half its height (a tap anywhere on 10's board plays the night's next
/// step) is no part; the parts inside it are asked.
List<Element> tapTakers(WidgetTester tester) {
  final screen = Offset.zero & tester.view.physicalSize;
  final out = <Element>[];
  void visit(Element e) {
    if (e.widget is UntilTouched ||
        e.widget is ModalBarrier ||
        e.widget is TextFieldTapRegion) {
      return;
    }
    final box = e.renderObject;
    if (takesTapOrHold(e.widget) &&
        box is RenderBox &&
        box.hasSize &&
        box.attached &&
        _fingerReaches(box) &&
        !_holdsField(box) &&
        !_isPage(_drawnRect(box), screen)) {
      out.add(e);
    }
    e.visitChildren(visit);
  }

  tester.binding.rootElement?.visitChildren(visit);
  return out;
}

/// Whether a finger can reach [box] at all: every box round it paints it and
/// none ignores the pointer.
bool _fingerReaches(RenderBox box) {
  RenderObject child = box;
  for (var parent = box.parent; parent != null; parent = parent.parent) {
    if (!parent.paintsChild(child)) return false;
    if (parent is RenderIgnorePointer && parent.ignoring) return false;
    if (parent is RenderAbsorbPointer && parent.absorbing) return false;
    child = parent;
  }
  return true;
}

bool _isPage(Rect rect, Rect screen) =>
    rect.width >= screen.width - 0.5 && rect.height > screen.height / 2;

/// The part a detector belongs to: the nearest widgets round it that are
/// not plumbing, innermost first.
String partOf(Element detector) {
  final names = <String>[];
  detector.visitAncestorElements((e) {
    final type = '${e.widget.runtimeType}';
    if (!type.startsWith('_') && !_plumbing.contains(type)) names.add(type);
    return names.length < 3;
  });
  return names.isEmpty ? 'a detector' : names.join(' in ');
}

const _plumbing = {
  'GestureDetector',
  'RawGestureDetector',
  'Listener',
  'Semantics',
  'ExcludeSemantics',
  'MergeSemantics',
  'RepaintBoundary',
  'MouseRegion',
  'Builder',
  'LayoutBuilder',
  'Align',
  'Padding',
  'SizedBox',
  'Center',
  'ConstrainedBox',
  'Material',
  'InkWell',
  'InkResponse',
  'Pressable',
  'PressLayer',
  'PressFade',
  'PressSink',
  'FocusableActionDetector',
  'Focus',
  'Actions',
  'Shortcuts',
};

List<RenderPressLayer> _presses(WidgetTester tester) {
  final out = <RenderPressLayer>[];
  void visit(RenderObject r, bool shown) {
    if (shown && r is RenderPressLayer && r.hasSize) out.add(r);
    r.visitChildren((c) => visit(c, shown && r.paintsChild(c)));
  }

  final root = tester.binding.rootElement?.renderObject;
  if (root != null) visit(root, true);
  return out.take(8).toList();
}

/// The words of every text field on screen: they change when the player
/// types (a field that arrives with its words, 01's name, is not typing).
Map<RenderEditable, String> _typed(Map<RenderBox, Rect> parts) => {
  for (final p in parts.keys.whereType<RenderEditable>())
    p: p.text?.toPlainText() ?? '',
};

String? _words(RenderBox part) =>
    part is RenderParagraph ? part.text.toPlainText() : null;

const _placePicture =
    'place it by the page alone, never by the body under it or the keyboard '
    '(screen_frame_layout.dart, _FillArt)';
const _keepShape =
    'keep the shape under it the same on the screens that swap '
    '(join_screen.dart, OpeningWait; JoinView.formRoom)';

/// Records the layout of every part on every frame [open] draws (the state's
/// build and its settling) until the player first does something (a finger
/// down, a word typed: what follows is their doing, not the opening): the
/// problems, one line each. A part whose own words changed is new content,
/// not a part pushed.
Future<List<String>> openingProblems(
  WidgetTester tester,
  Future<void> Function() open,
) async {
  final problems = <String>[];
  Map<RenderBox, Rect>? last;
  Map<RenderBox, String?> words = {};
  var typed = <RenderEditable, String>{};
  var frame = 0;
  var on = true;
  void touched(PointerEvent event) {
    if (event is PointerDownEvent) on = false;
  }

  GestureBinding.instance.pointerRouter.addGlobalRoute(touched);
  // Where each landmark was first drawn, and those already reported.
  final first = <String, List<Rect>>{};
  final firstFrame = <String, int>{};
  final told = <String>{};
  void watch(Duration _) {
    if (!on) return;
    frame++;
    final now = _parts(tester, layout: true);
    final fields = _typed(now);
    if (fields.entries.any((f) => (typed[f.key] ?? f.value) != f.value)) {
      on = false;
      return;
    }
    typed = fields;
    final seen = <String, List<Rect>>{};
    for (final MapEntry(key: part, value: rect) in now.entries) {
      if (_named[part] case final name?) {
        (seen[name] ??= []).add(rect);
      }
    }
    for (final MapEntry(key: name, value: rects) in seen.entries) {
      final at = first[name];
      if (at == null) {
        first[name] = rects;
        firstFrame[name] = frame;
        continue;
      }
      for (final rect in rects) {
        if (told.contains(name) || at.any((a) => !_moved(a, rect))) continue;
        told.add(name);
        problems.add(
          '$name, first drawn at ${_at(at.first)} in frame '
          '${firstFrame[name]}, is drawn at ${_at(rect)} in frame $frame '
          '(another screen\'s, or the same one laid out again): a landmark '
          'stays where it was first drawn, across a cut or a crossfade. Fix: '
          '${name.startsWith('the picture') ? _placePicture : _keepShape}',
        );
      }
    }
    for (final MapEntry(key: part, value: rect) in now.entries) {
      if (_named[part] != null) continue;
      final was = last?[part];
      if (was == null || !_moved(was, rect)) continue;
      if (words[part] != _words(part)) continue;
      problems.add(
        '${describePart(part)}, on the screen since an earlier frame, moved '
        'from ${_at(was)} to ${_at(rect)} in frame $frame: something that '
        'arrived after it pushed it (keep its room from the first frame, or '
        'let it appear in place)',
      );
    }
    last = now;
    words = {for (final p in now.keys) p: _words(p)};
    SchedulerBinding.instance.addPostFrameCallback(watch);
  }

  SchedulerBinding.instance.addPostFrameCallback(watch);
  try {
    await open();
  } finally {
    on = false;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(touched);
  }
  return problems.toSet().toList();
}
