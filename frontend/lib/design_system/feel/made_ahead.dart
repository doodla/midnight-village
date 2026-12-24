import 'dart:async';
import 'dart:collection';
import 'dart:ui' show SceneBuilder;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'ambient.dart';

/// The screen that comes next, to be made while the one before it is quiet
/// (`SceneSwitcher.ahead`): its [stage] and its [child], from what every
/// player at the table knows and nothing else. The same [child] is not built
/// again.
class SceneAhead<T> {
  const SceneAhead({required this.stage, required this.child});

  final T stage;
  final Widget child;
}

/// Where a screen is on its way in and out.
enum Presence {
  /// Made ahead, out of sight and out of reach: no ticker, timer, sound or
  /// request may start in it.
  ahead,

  /// Made ahead and coming in now.
  arriving,

  /// The screen shown (or one that was not made ahead).
  shown,

  /// Going, for the eyes only: what a finger held open is closed.
  leaving,
}

enum _Told { presence, hidden, leaving }

/// Tells a screen its [Presence].
class AheadScope extends InheritedModel<Object> {
  const AheadScope({
    super.key,
    required this.presence,
    this.steps,
    required super.child,
  });

  final Presence presence;
  final QuietSteps? steps;

  static Presence of(BuildContext context) =>
      InheritedModel.inheritFrom<AheadScope>(
        context,
        aspect: _Told.presence,
      )?.presence ??
      Presence.shown;

  /// Whether the screen is out of sight ([Presence.ahead]): told again only
  /// when it comes in.
  static bool hidden(BuildContext context) =>
      InheritedModel.inheritFrom<AheadScope>(
        context,
        aspect: _Told.hidden,
      )?.presence ==
      Presence.ahead;

  /// Whether the screen is going: told again only when that changes.
  static bool leaving(BuildContext context) =>
      InheritedModel.inheritFrom<AheadScope>(
        context,
        aspect: _Told.leaving,
      )?.presence ==
      Presence.leaving;

  /// [leaving], asked once (in a gesture): told nothing later.
  static bool isLeaving(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AheadScope>()?.presence ==
      Presence.leaving;

  static QuietSteps? _stepsOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AheadScope>()?.steps;

  @override
  bool updateShouldNotify(AheadScope old) =>
      presence != old.presence || steps != old.steps;

  @override
  bool updateShouldNotifyDependent(AheadScope old, Set<Object> dependencies) =>
      dependencies.contains(_Told.presence) && presence != old.presence ||
      dependencies.contains(_Told.hidden) &&
          (presence == Presence.ahead) != (old.presence == Presence.ahead) ||
      dependencies.contains(_Told.leaving) &&
          (presence == Presence.leaving) != (old.presence == Presence.leaving);
}

/// [open] in [child]'s place while a finger holds it open; a screen going
/// shows [child] from its first frame out, so nothing held open is seen in a
/// change, whatever the finger does.
class HeldOpen extends StatelessWidget {
  const HeldOpen({super.key, required this.open, required this.child});

  /// Null: nothing is held.
  final Widget? open;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      open != null && !AheadScope.leaving(context) ? open! : child;
}

/// Does [then] once, after the frame [child]'s screen is shown at rest in
/// ([Presence.shown]; a screen that was not made ahead: its first).
class OnceShown extends StatefulWidget {
  const OnceShown({super.key, required this.then, required this.child});

  final void Function(BuildContext context) then;
  final Widget child;

  @override
  State<OnceShown> createState() => _OnceShownState();
}

class _OnceShownState extends State<OnceShown> {
  var _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AheadScope.of(context) != Presence.shown || _done) return;
    _done = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.then(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Work done one step at a time, each in a frame of its own, only while
/// nothing moves, no finger is down ([FingerDown]) and [busy] says no. A
/// step that has to wait is tried again; nothing ever waits for a step.
class QuietSteps {
  QuietSteps({required this.busy}) {
    // Fingers are only watched while someone listens.
    FingerDown.instance.addListener(_heard);
  }

  final bool Function() busy;
  final _steps = ListQueue<VoidCallback>();
  Timer? _timer;

  /// Between two steps, so a frame and a touch always fit between them.
  static const gap = Duration(milliseconds: 50);

  bool get isEmpty => _steps.isEmpty;

  void add(VoidCallback step) {
    if (!_steps.contains(step)) _steps.add(step);
    _timer ??= Timer(gap, _next);
  }

  void remove(VoidCallback step) => _steps.remove(step);

  void _heard() {}

  void _next() {
    _timer = null;
    if (_steps.isEmpty) return;
    final quiet =
        SchedulerBinding.instance.transientCallbackCount == 0 &&
        !FingerDown.instance.value &&
        !busy();
    if (quiet) _steps.removeFirst()();
    if (_steps.isNotEmpty) _timer ??= Timer(gap, _next);
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    _steps.clear();
  }

  void dispose() {
    clear();
    FingerDown.instance.removeListener(_heard);
  }
}

/// A piece of a screen that is a step of its own while the screen is made
/// ahead ([QuietSteps], in the order the pieces are met): nothing until its
/// turn, and there at once when the screen comes in before it.
class AheadPart extends StatefulWidget {
  const AheadPart({super.key, required this.child});

  final Widget child;

  @override
  State<AheadPart> createState() => _AheadPartState();
}

class _AheadPartState extends State<AheadPart> {
  var _made = false;
  QuietSteps? _steps;

  void _make() => setState(() => _made = true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final hidden = AheadScope.hidden(context);
    final steps = AheadScope._stepsOf(context);
    _steps?.remove(_make);
    _steps = null;
    if (_made) return;
    if (hidden && steps != null) {
      _steps = steps..add(_make);
    } else {
      _made = true;
    }
  }

  @override
  void dispose() {
    _steps?.remove(_make);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _made ? widget.child : const SizedBox.shrink();
}

/// A screen's own layer. [unseen], everything in it is laid out and its
/// drawing is recorded, and none of it is on the screen: shown, it is there
/// as recorded.
class Unseen extends SingleChildRenderObjectWidget {
  const Unseen({super.key, required this.unseen, super.child});

  final bool unseen;

  @override
  RenderUnseen createRenderObject(BuildContext context) =>
      RenderUnseen(unseen: unseen);

  @override
  void updateRenderObject(BuildContext context, RenderUnseen renderObject) =>
      renderObject.unseen = unseen;
}

class RenderUnseen extends RenderProxyBox {
  RenderUnseen({required bool unseen}) : _unseen = unseen;

  bool _unseen;
  bool get unseen => _unseen;
  set unseen(bool unseen) {
    if (unseen == _unseen) return;
    _unseen = unseen;
    if (layer case final _UnseenLayer layer) layer.unseen = unseen;
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OffsetLayer? oldLayer,
  }) =>
      (oldLayer is _UnseenLayer ? oldLayer : _UnseenLayer())..unseen = _unseen;

  @override
  bool paintsChild(RenderBox child) => !_unseen;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !_unseen && super.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (!_unseen) super.visitChildrenForSemantics(visitor);
  }
}

class _UnseenLayer extends OffsetLayer {
  var _unseen = false;
  set unseen(bool unseen) {
    if (unseen == _unseen) return;
    _unseen = unseen;
    markNeedsAddToScene();
  }

  @override
  void addToScene(SceneBuilder builder) {
    if (!_unseen) super.addToScene(builder);
  }

  @override
  bool findAnnotations<S extends Object>(
    AnnotationResult<S> result,
    Offset localPosition, {
    required bool onlyFirst,
  }) =>
      !_unseen &&
      super.findAnnotations<S>(result, localPosition, onlyFirst: onlyFirst);
}
