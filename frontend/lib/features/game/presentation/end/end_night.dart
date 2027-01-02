import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/feel/press.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/art_picture.dart';
import '../../../../design_system/primitives/button_keys.dart';
import '../../../../design_system/primitives/paper_piece.dart';
import '../../../../design_system/skin/dress_style.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_story.dart';
import '../../domain/night_timeline.dart';
import 'end_reveal.dart';

export 'end_night_board.dart';

// What happened, on the board (docs/specs/frontend/end-board.md, section 8):
// the night replayed on the cards where they lie. [EndNight] is which step
// the board shows and the clock of that step's motion; the board's pieces
// read it through [EndNightScope]. The settled board is never rebuilt for the
// night: it is hidden as it is ([NightHides]) and shown again exactly as it
// was, and the night is a layer of its own over it.

/// The night of What happened: off (the settled board), or at one step of
/// [story], with the clock of that step's motion. Step 0 is the deal (every
/// card turns to the face it was dealt); step i is the story's i-th. A
/// player steps through at their own pace: [next] (a tap, a swipe) finishes
/// the motion playing, else plays the next step, and after the last goes
/// back to the result; [back] shows the step before. Nothing advances by
/// itself.
class EndNight extends ChangeNotifier {
  EndNight({required TickerProvider vsync})
    : clock = AnimationController(vsync: vsync);

  /// The motion of the step shown: 0 as it starts, 1 when it is done.
  final AnimationController clock;

  /// The clock as the reveal's pieces read one ([RevealTurn], `revealPaint`).
  late final driver = EndRevealDriver(clock);

  EndStory? story;

  /// Every change is a cut (reduce motion, a screen reader).
  bool cut = false;

  /// "Go on" is on the board's lower edge: in every story, while a step is
  /// left. Gone after a first lesson, it left players pressing where it was.
  bool get goesOn => on && _step! < story!.steps.length;

  int? _step;

  /// Since the last step was gone on to.
  Stopwatch? _lastCame;

  /// Told as the night falls (true) and as it lifts, at its end or stepped
  /// back from; never inside a build (new results close it there).
  ValueChanged<bool>? turned;

  void _turned() {
    final tell = turned, now = on;
    if (tell == null) return;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => tell(now));
    } else {
      tell(now);
    }
  }

  /// The step shown (0: the deal); null when the night is off.
  int? get step => _step;
  bool get on => _step != null;

  /// The deal: the cards turning from the result to the faces dealt.
  bool get opening => _step == 0;

  /// The story's step shown; null at the deal and by day.
  StoryStep? get current {
    final s = story, i = _step;
    if (s == null || i == null || i == 0 || i > s.steps.length) return null;
    return s.steps[i - 1];
  }

  /// The step's line, for the banner: the deal's, or the step's; in their
  /// place, until the step changes, what [say] was given.
  String get line => _said ?? current?.line ?? StoryCopy.dealt;

  String? _said;

  /// [words] in the banner in place of the step's line, until the step
  /// changes (the table has moved on: play again). Nothing by day.
  void say(String words) {
    if (!on || _said == words) return;
    _said = words;
    notifyListeners();
  }

  /// The faces before the step shown, and after it.
  StoryFaces get before {
    final i = _step ?? 0;
    return i <= 1 ? story!.dealt : story!.before(i - 1);
  }

  StoryFaces get after => current?.after ?? story!.dealt;

  /// Where each card the night shows is drawn, by its place (a player's
  /// card on the board, a middle card in the foot): what the thread to a
  /// middle card is tied between, and what the tests find.
  GlobalKey placeKey(CardPlace place) =>
      _keys.putIfAbsent(place, GlobalKey.new);
  final _keys = <CardPlace, GlobalKey>{};

  /// Every place given a key so far.
  Iterable<CardPlace> get placed => _keys.keys;

  /// The board as it was last planned (its window's room): what the foot
  /// reads to know whether the step's middle cards are lifted onto the
  /// board or stay in the foot ([nightInFoot]).
  final laidOut = ValueNotifier<EndBoardPlan?>(null);

  /// The night plays on a board that scrolls: its window has the room of the
  /// line in the foot too ([EndBoardPlan.nightMore]).
  bool get tallWindow => on && (laidOut.value?.scrolls ?? false);

  /// How far the board's window has scrolled: a thread down to the foot
  /// follows the board.
  final scrolled = ValueNotifier<double>(0);

  /// The night falls: the cards turn to the deal.
  void open() {
    if (story == null) return;
    _step = 0;
    _said = null;
    _play();
    notifyListeners();
    _turned();
  }

  void next() {
    if (!on) return;
    if (clock.isAnimating) {
      clock.value = 1;
      return;
    }
    if (_step! >= story!.steps.length) {
      // The second of two quick presses on "Go on" was not meant to leave.
      final came = _lastCame;
      if (came != null && came.elapsed < Motion.footWakes) return;
      return close();
    }
    _step = _step! + 1;
    if (!goesOn) {
      _lastCame = GestureBinding.instance.samplingClock.stopwatch()..start();
    }
    _said = null;
    _play();
    notifyListeners();
  }

  /// A swipe to the left is the next step, one to the right the one before.
  void swiped(DragEndDetails drag) {
    final v = drag.primaryVelocity ?? 0;
    if (v < 0) next();
    if (v > 0) back();
  }

  /// The step before, shown done; before the deal, the result.
  void back() {
    if (!on) return;
    if (_step == 0) return close();
    _step = _step! - 1;
    _said = null;
    clock.value = 1;
    notifyListeners();
  }

  /// Back to the result: the settled board, exactly as it was.
  void close() {
    if (!on) return;
    _step = null;
    _said = null;
    clock.value = 0;
    notifyListeners();
    _turned();
  }

  void _play() {
    clock.duration = opening ? Motion.scene : Motion.settle + Motion.quick;
    if (cut) {
      clock.value = 1;
    } else {
      unawaited(clock.forward(from: 0));
    }
  }

  double _span(double from, double to) =>
      ((clock.value - from) / (to - from)).clamp(0.0, 1.0);

  /// How far every card has turned from the result to the deal.
  double dealTurn() => opening ? _span(0, 1) : 1;

  /// How much of the step's twine is drawn.
  double drawn() => _span(0, 0.6);

  /// How far the cards the step moved have turned to their new faces.
  double moveTurn() => _span(0.45, 1);

  @override
  void dispose() {
    clock.dispose();
    laidOut.dispose();
    scrolled.dispose();
    super.dispose();
  }
}

/// The night of the board below; its dependents are built again when the
/// step changes (never on a tick of the clock).
class EndNightScope extends InheritedNotifier<EndNight> {
  const EndNightScope({
    super.key,
    required EndNight night,
    required super.child,
  }) : super(notifier: night);

  /// The night, and a rebuild when its step changes.
  static EndNight? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EndNightScope>()?.notifier;

  /// The night, without a rebuild.
  static EndNight? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EndNightScope>()?.notifier;
}

/// [child] as it is, hidden while the night plays: not painted and not
/// read out, and kept, so the result comes back exactly as it was.
class NightHides extends StatelessWidget {
  const NightHides({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    if (night == null) return child;
    return ExcludeSemantics(
      excluding: night.on,
      child: RevealPaint(
        clock: night,
        opacity: () => night.on ? 0 : 1,
        child: child,
      ),
    );
  }
}

/// The sky at night, over the dawn: a veil of the night's ground over all
/// of it (the moon, under the hills and the roofs, is in the sky's own
/// layers: [NightMoon]). It comes and goes over a scene's length (a cut
/// with reduce motion), and is nothing at all by day.
class NightSky extends StatelessWidget {
  const NightSky({super.key});

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    final mood = context.skin.mood;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: night?.on ?? false ? 1 : 0,
          duration: _sceneOf(context, night),
          child: ColoredBox(
            color: mood.nightBase.withValues(alpha: mood.veilFromAlpha),
          ),
        ),
      ),
    );
  }
}

Duration _sceneOf(BuildContext context, EndNight? night) =>
    night?.cut ?? true ? Duration.zero : Motion.within(context, Motion.scene);

/// The moon at night, between the sky plate and the hills and roofs (the
/// dawn sky's slot): the night's ground laid over the plate and the moon up
/// at the left, where the lantern is not, at the skin's size. Nothing by
/// day.
class NightMoon extends StatelessWidget {
  const NightMoon({super.key});

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    final skin = context.skin;
    final mood = skin.mood;
    final scene = skin.art.layeredScene(LayeredSceneId.nightVillage);
    final moon = scene.layers.whereType<SceneLayer>().firstWhere(
      (l) => l.file == 'moon',
    );
    final width = skin.parts.nightMoonWidth;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: night?.on ?? false ? 1 : 0,
          duration: _sceneOf(context, night),
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: mood.nightBase.withValues(alpha: mood.veilMidAlpha),
                ),
              ),
              Positioned(
                left: skin.parts.nightMoonAt.dx,
                top: skin.parts.nightMoonAt.dy,
                width: width,
                height: width * moon.size.height / moon.size.width,
                child: ArtPicture(
                  skin.art.layer(LayeredSceneId.nightVillage, moon),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The board's window over the foot, as a column lays them out, and
/// [NightGoOn] over both: its paper hangs on the foot's lip, its words from
/// there down, and a finger hits it on the board and on the foot alike.
class EndBoardOverFoot extends StatelessWidget {
  const EndBoardOverFoot({super.key, required this.window, required this.foot});

  final Widget window;
  final Widget foot;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _BoardOverFoot(),
    children: [
      LayoutId(id: _Part.page, child: const _NightPage()),
      LayoutId(id: _Part.window, child: window),
      LayoutId(id: _Part.foot, child: foot),
      // No part of its own: a change of screen pairs one foot with one foot.
      LayoutId(id: _Part.goOn, child: const NightGoOn()),
    ],
  );
}

/// The page under the board and the foot: at night a touch on it, where it
/// meets no button, plays as one on the board does. It lies under the
/// buttons, not round them, so one that is busy keeps its touch.
class _NightPage extends StatelessWidget {
  const _NightPage();

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    if (night == null || !night.on) return const SizedBox.expand();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: night.next,
      onHorizontalDragEnd: night.swiped,
      child: const SizedBox.expand(),
    );
  }
}

enum _Part { page, window, foot, goOn }

class _BoardOverFoot extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    layoutChild(_Part.page, BoxConstraints.tight(size));
    final wide = BoxConstraints(maxWidth: size.width);
    final foot = layoutChild(_Part.foot, wide);
    final top = size.height - foot.height;
    layoutChild(
      _Part.window,
      wide.copyWith(minHeight: math.max(0, top), maxHeight: math.max(0, top)),
    );
    positionChild(_Part.window, Offset.zero);
    positionChild(_Part.foot, Offset((size.width - foot.width) / 2, top));
    final goOn = layoutChild(_Part.goOn, wide);
    positionChild(
      _Part.goOn,
      Offset(
        (size.width - goOn.width) / 2,
        top - EndMetrics.lip - Space.xxs - NightGoOn.reach,
      ),
    );
  }

  @override
  bool shouldRelayout(_BoardOverFoot old) => false;
}

/// "Go on", the button of the night: on a small scrap of bone paper on the
/// board's lower edge, in every story until the last step. A tap on the board
/// does the same, and so does its place once it is gone.
class NightGoOn extends StatefulWidget {
  const NightGoOn({super.key});

  /// Its words grow this far: larger, they lie on the middle cards under it
  /// on a short phone.
  static const maxScale = 1.3;

  /// How far above the paper a finger still hits it.
  static const reach = Space.xl;

  @override
  State<NightGoOn> createState() => _NightGoOnState();
}

class _NightGoOnState extends State<NightGoOn> {
  /// The paper's room round its words.
  static const _across = Space.sm, _down = Space.xxs;

  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    if (night == null || !night.on || !night.goesOn) {
      return const SizedBox.shrink();
    }
    final name = context.skin.typography.name;
    final ink = PaperPiece.inkOf(context, PaperPart.scrap);
    final words = MediaQuery.withClampedTextScaling(
      maxScaleFactor: NightGoOn.maxScale,
      child: Text(
        StoryCopy.goOn,
        maxLines: 1,
        style: name.copyWith(color: ink),
      ),
    );
    return Semantics(
      button: true,
      label: StoryCopy.goOn,
      excludeSemantics: true,
      onTap: night.next,
      child: ButtonKeys(
        onTap: night.next,
        held: false,
        onFocus: (on) => setState(() => _focused = on),
        child: Pressable(
          builder: (context, press, _) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: night.next,
            onHorizontalDragEnd: night.swiped,
            child: Padding(
              padding: const EdgeInsets.only(top: NightGoOn.reach),
              child: PaperPiece(
                part: PaperPart.scrap,
                id: StoryCopy.goOn,
                press: press,
                lifted: _focused,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _across,
                    vertical: _down,
                  ),
                  child: words,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
