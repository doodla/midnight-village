import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/art_picture.dart';
import '../../../../design_system/primitives/paper_scrap.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board.dart';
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
  EndNight({required TickerProvider vsync, this.cue = false})
    : firstTime = cue,
      clock = AnimationController(vsync: vsync),
      _lift = AnimationController(
        vsync: vsync,
        duration: Motion.scene,
        animationBehavior: AnimationBehavior.preserve,
      ) {
    _lift.addStatusListener(
      (status) => lifting.value = status == AnimationStatus.forward,
    );
  }

  /// The motion of the step shown: 0 as it starts, 1 when it is done.
  final AnimationController clock;

  /// As long as the sky takes to lift off the result ([NightSky]), and as
  /// long where that is a cut.
  final AnimationController _lift;

  /// The story has just closed. What comes back under the finger that closed
  /// it (`EndOwnLine`) takes no touch yet: a second quick tap on "Go on" at
  /// the last step would open the story again.
  final lifting = ValueNotifier(false);

  /// The clock as the reveal's pieces read one ([RevealTurn], `revealPaint`).
  late final driver = EndRevealDriver(clock);

  EndStory? story;

  /// Every change is a cut (reduce motion, a screen reader).
  bool cut = false;

  /// The cue that the board goes on ([NightCue]), at every step until this
  /// phone has once closed the story from its last step ([taught] is then
  /// told, once).
  bool cue;
  VoidCallback? taught;

  /// This phone had never reached a story's end as the board opened. Fixed for
  /// the board's life, so learning the cue moves nothing.
  final bool firstTime;

  /// The foot keeps the room of the player's own line at night: the cue lies
  /// in it. Set as the board is laid out (`EndFootBand.cueBeside`).
  bool keepsLine = false;

  /// Where the cue is drawn: the threads down to the foot go round it.
  final cueKey = GlobalKey();

  void _learned() {
    if (!cue) return;
    cue = false;
    if (taught case final taught?) _tell(taught);
  }

  int? _step;

  /// Told as the night falls (true) and as it lifts, at its end or stepped
  /// back from; never inside a build (new results close it there).
  ValueChanged<bool>? turned;

  void _turned() {
    final tell = turned, now = on;
    if (tell != null) _tell(() => tell(now));
  }

  void _tell(VoidCallback tell) {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      binding.addPostFrameCallback((_) => tell());
    } else {
      tell();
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
  /// line in the foot too ([EndBoardPlan.nightMore]), unless [keepsLine].
  bool get tallWindow => on && !keepsLine && (laidOut.value?.scrolls ?? false);

  /// How far the board's window has scrolled: a thread down to the foot
  /// follows the board.
  final scrolled = ValueNotifier<double>(0);

  /// The night falls: the cards turn to the deal.
  void open() {
    if (story == null) return;
    _step = 0;
    _said = null;
    _lift.value = 0;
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
    if (_step! >= story!.steps.length) return close();
    _step = _step! + 1;
    _said = null;
    _play();
    notifyListeners();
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
    if (_step! >= story!.steps.length) _learned();
    _step = null;
    _said = null;
    clock.value = 0;
    unawaited(_lift.forward(from: 0));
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
    _lift.dispose();
    lifting.dispose();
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

/// While the night plays, until this phone has once reached a story's end:
/// "Go on", a loose scrap of the kit's, at every step in the one place in
/// the foot: beside the way back where there is room (`EndFootBand.cueBeside`),
/// else where the player's own line lies by day (that line is away then). A
/// tap on it goes on, as one on the board does; for a screen reader it is a
/// button beside the banner's.
class NightCue extends StatelessWidget {
  const NightCue({super.key});

  @override
  Widget build(BuildContext context) {
    final night = EndNightScope.maybeOf(context);
    if (night == null || !night.on || !night.cue) {
      return const SizedBox.shrink();
    }
    return PaperScrap(
      key: night.cueKey,
      label: StoryCopy.goOn,
      pinned: false,
      onTap: night.next,
    );
  }
}
