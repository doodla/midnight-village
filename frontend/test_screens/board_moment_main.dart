// A standalone web entry that opens one moment of the night, the same on the
// painted board and on today's, for a judge of how smoothly each is drawn
// (`tool/board_moment.py` builds and serves it). Not part of the app: nothing
// imports it, and it needs no server of the game: its table is the recorded
// Seer's (`contract_samples/`), handed in at the build and grown to ten long
// names (`tenLong`).
//
//   ?scene=board | today   which board
//   &players=10            5 to 10 friends
//   &auto=0                stands still; `mvPlay()` starts one run
//   &auto=1                plays run after run by itself
//   &touch=1               opens at night, the own card for a real finger
//   &finger=1              a run plays the light, then waits for a real finger
//                          on the own card; for a slowed-down machine
//
// `window.mvCard` is the middle of the player's own card, [x, y] in CSS pixels,
// from the first `light:end` on (with `touch=1`: from 'ready' on). A real finger
// there in a run, once `light:end` is written and before the run's own finger
// comes ([_opensAt]), takes that finger's place: the run ends after it lifts.
//
// `window.mvLightTakes` is how many milliseconds the painted board's light moves
// for from `light:start` on: the moon, then the light, in which the lantern
// begins to swing. After it all stands still
// until a finger comes, and the hour after the night is taken in.
//
// `window.mvFrames` is every frame so far: when it was begun and when it was on
// the glass (`performance.now()`), and how long it took to build and to draw.
//
// `window.mvMoment` is 'loading', then 'ready' (every picture unpacked, the
// first screen still), 'running' in a run, 'back' on the way back to the first
// screen, and 'ready' again.
//
// A run: the light changes, the own card is held open, it is let go. Each
// starts at its own time after the run's start, by the clock, whatever the
// frames did ([_opensAt], [_closesAt], [_endsAt]). Marks, in both scenes:
// run, light, card-open and card-close, each `:start` and `:end`. An `:end`
// stands at the time the last frame of that part was drawn (`FrameTiming`). It
// is written, with that earlier time, once the first frame after that part's
// time is drawn: light's when nothing has moved for a moment ([_lightOver]). All
// of a run's are there when it goes 'back'.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_host.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/night_pick.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/design_system/skin_loader.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';
import 'package:web/web.dart' as web;

import '../test/helpers/sheet/sheet_data.dart';

/// The recorded `/me/`, base64 (`tool/board_moment.py`).
const _recorded = String.fromEnvironment('MOMENT_ME');

const _opensAt = Duration(milliseconds: 4500);
const _closesAt = Duration(milliseconds: 6500);
const _endsAt = Duration(milliseconds: 8000);

/// The run's own finger, beside a real one.
const _ownFinger = 900;

@JS('mvMoment')
external set _moment(String said);

@JS('mvCard')
external set _card(JSArray<JSNumber> middle);

@JS('mvLightTakes')
external set _lightTakes(int milliseconds);

@JS('mvFrames')
external set _framesTold(JSArray<JSArray<JSNumber>> frames);

@JS('mvPlay')
external set _playFrom(JSFunction play);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _moment = 'loading';
  _lightTakes =
      (BoardGround.moonGoes * BoardHour.night.lightFrom +
              BoardGround.lanternSwings)
          .inMilliseconds;
  final asked = Uri.base.queryParameters;
  await SkinLoader().prepare(SkinId.fallback.skin);
  runApp(
    ProviderScope(
      overrides: [learnedCuesProvider.overrideWith(_AllLearned.new)],
      child: _Moment(
        bold: asked['scene'] != 'today',
        me: _table(int.tryParse(asked['players'] ?? '') ?? 10),
        plays: asked['auto'] == '1',
        touch: asked['touch'] == '1',
        finger: asked['finger'] == '1',
      ),
    ),
  );
}

Map<String, dynamic> _table(int players) => tableOf(
  tenLong(
    jsonDecode(utf8.decode(base64.decode(_recorded))) as Map<String, dynamic>,
  ),
  leave: {for (final (name, _) in tenNames.skip(players.clamp(5, 10))) name},
);

class _AllLearned extends LearnedCues {
  @override
  Set<Cue> build() => Cue.values.toSet();
}

class _Moment extends StatefulWidget {
  const _Moment({
    required this.bold,
    required this.me,
    required this.plays,
    required this.touch,
    required this.finger,
  });

  final bool bold;
  final Map<String, dynamic> me;
  final bool plays;
  final bool touch;
  final bool finger;

  @override
  State<_Moment> createState() => _MomentState();
}

class _MomentState extends State<_Moment> {
  late var _night = widget.touch;
  final _home = GlobalKey();
  Completer<void>? _boardStill = Completer();
  var _still = false;

  /// When the last frame was drawn, and the parts that are over and wait for
  /// their `:end`, with the time each was over.
  var _drawn = 0.0;
  final _owed = <(String, double)>[];
  String? _part;
  Timer? _partEnds;

  /// A real finger in this run: there once it is down on the own card, done
  /// once it has lifted.
  Completer<void>? _real;

  double get _now => web.window.performance.now();

  @override
  void initState() {
    super.initState();
    _framesTold = _told;
    SchedulerBinding.instance.addTimingsCallback(_frames);
    _playFrom = (() => unawaited(_play())).toJS;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_begin()));
  }

  final _told = <JSArray<JSNumber>>[].toJS;

  void _frames(List<FrameTiming> frames) {
    for (final frame in frames) {
      _told.add(
        [
          frame.timestampInMicroseconds(FramePhase.buildStart) / 1000,
          frame.timestampInMicroseconds(FramePhase.rasterFinish) / 1000,
          frame.buildDuration.inMicroseconds / 1000,
          frame.rasterDuration.inMicroseconds / 1000,
        ].map((n) => n.toJS).toList().toJS,
      );
      double at(FramePhase phase) =>
          frame.timestampInMicroseconds(phase) / 1000;
      while (_owed.isNotEmpty && at(FramePhase.buildStart) >= _owed.first.$2) {
        final (part, _) = _owed.removeAt(0);
        _mark('$part:end', _drawn);
        if (part == 'run') _moment = 'back';
      }
      _drawn = at(FramePhase.rasterFinish);
    }
  }

  Future<void> _begin() async {
    if (_home.currentContext case final context? when !widget.bold) {
      SceneSwitcher.precacheHeader(context);
      final art = context.skin.art;
      await precacheArt(
        [
          ...SkyStage.art(context.skin),
          for (final seat in NightSeat.seatsOf(widget.me))
            if (seat.token case final token?)
              (art.token(token), const Size.square(24)),
        ],
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        bundle: DefaultAssetBundle.of(context),
      );
    }
    await _ready();
    while (widget.plays && mounted) {
      await Future<void>.delayed(const Duration(seconds: 1));
      await _play();
    }
  }

  /// Once the board has said it is still, and no frame has come for a while.
  Future<void> _ready() async {
    if (widget.bold) await _boardStill?.future;
    for (var quiet = 0; quiet < 6 || _owed.isNotEmpty; quiet++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (SchedulerBinding.instance.hasScheduledFrame) quiet = -1;
    }
    if (_night) _tellCard();
    _still = true;
    _moment = 'ready';
  }

  void _tellCard() {
    final card = _ownCard();
    final middle = card.localToGlobal(card.size.center(Offset.zero));
    _card = [middle.dx.toJS, middle.dy.toJS].toJS;
  }

  /// Ends the light's part once no frame has been asked for in a while.
  Future<void> _lightOver() async {
    for (var quiet = 0; quiet < 6; quiet++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (_part != 'light') return;
      if (SchedulerBinding.instance.hasScheduledFrame) quiet = -1;
    }
    _tellCard();
    _ends();
    SchedulerBinding.instance.scheduleFrame();
  }

  void _mark(String name, [double? at]) => web.window.performance.mark(
    name,
    web.PerformanceMarkOptions(startTime: at ?? _now),
  );

  void _starts(String part) {
    _ends();
    _part = part;
    _mark('$part:start');
  }

  void _ends() {
    _partEnds?.cancel();
    if (_part case final part?) _owed.add((part, _now));
    _part = null;
  }

  Future<void> _play() async {
    if (!_still) return;
    _still = false;
    _real = null;
    final began = Stopwatch()..start();
    Future<void> until(Duration at) => Future.delayed(at - began.elapsed);
    _moment = 'running';
    _mark('run:start');
    if (!widget.touch) {
      _starts('light');
      setState(() => _night = true);
      final light = _lightOver();
      await (widget.finger ? light : until(_opensAt));
    }
    final from = widget.touch ? _opensAt : Duration.zero;
    if (widget.finger || _real != null) {
      await (_real ??= Completer()).future;
      await Future<void>.delayed(_endsAt - _closesAt);
    } else {
      _finger(down: true);
      await until(_closesAt - from);
      _finger(down: false);
      await until(_endsAt - from);
    }
    _ends();
    _owed.add(('run', _now));
    // The way back to dusk is the judge's own, not the night's: it begins once
    // the run is written down.
    while (_owed.isNotEmpty) {
      SchedulerBinding.instance.scheduleFrame();
      await SchedulerBinding.instance.endOfFrame;
    }
    if (!widget.touch) {
      _boardStill = Completer();
      setState(() => _night = false);
    }
    await _ready();
  }

  /// A finger on the middle of the own card, as the browser would send it.
  void _finger({required bool down}) {
    final card = _ownCard();
    final at = card.localToGlobal(card.size.center(Offset.zero));
    final time = Duration(microseconds: (_now * 1000).round());
    final view = View.of(context).viewId;
    GestureBinding.instance.handlePointerEvent(
      down
          ? PointerDownEvent(
              pointer: _ownFinger,
              position: at,
              timeStamp: time,
              viewId: view,
            )
          : PointerUpEvent(
              pointer: _ownFinger,
              position: at,
              timeStamp: time,
              viewId: view,
            ),
    );
  }

  RenderBox _ownCard() {
    final keys = <Key>{BoldNight.ownKey, OwnNightCard.boardKey};
    RenderBox? found;
    void look(Element element) {
      if (keys.contains(element.widget.key)) {
        found = element.renderObject as RenderBox?;
      }
      if (found == null) element.visitChildElements(look);
    }

    context.visitChildElements(look);
    return found!;
  }

  /// Marks the card's two parts from the finger itself, a real one or
  /// [_finger]'s.
  void _touched(PointerEvent event) {
    if (!_night) return;
    final card = _ownCard();
    final on = (Offset.zero & card.size).contains(
      card.globalToLocal(event.position),
    );
    if (event is PointerDownEvent && !on) return;
    if (event is! PointerDownEvent && _part != 'card-open') return;
    _starts(event is PointerDownEvent ? 'card-open' : 'card-close');
    if (event.pointer != _ownFinger) {
      final real = _real ??= Completer();
      if (event is! PointerDownEvent && !real.isCompleted) real.complete();
    }
    if (event is! PointerDownEvent) {
      _partEnds = Timer(_endsAt - _closesAt, () {
        _ends();
        SchedulerBinding.instance.scheduleFrame();
      });
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: skinTheme(SkinId.fallback.skin),
    builder: (context, app) => GroundScope(
      ground: GroundKind.night,
      child: Listener(
        onPointerDown: _touched,
        onPointerUp: _touched,
        onPointerCancel: _touched,
        child: widget.bold ? BoardHost(child: app!) : app,
      ),
    ),
    home: KeyedSubtree(
      key: _home,
      child: widget.bold
          ? _bold()
          : SceneSwitcher<bool>(
              stage: _night,
              changeBetween: (_, to) =>
                  to ? TableChanges.nightfallOnBoard : PhaseChange.crossfade,
              child: _night ? _today() : _TodaysTable(widget.me),
            ),
    ),
  );

  Future<ChooseAnswer> _choose(String stage, List<NightPick> picks) async =>
      ChooseAnswer.taken;

  Widget _bold() {
    final prompt = ChoosePrompt.fromMe(widget.me);
    return BoldNight(
      game: 'moment',
      seats: NightSeat.seatsOf(widget.me),
      selfId: selfIn(widget.me),
      prompt: prompt,
      face: NightReport.fromMe(widget.me).you(prompt),
      countdown: const Countdown.held(14),
      onChoose: _choose,
      hour: _night ? BoardHour.night : BoardHour.dusk,
      onStill: () {
        final still = _boardStill;
        _boardStill = null;
        still?.complete();
      },
    );
  }

  Widget _today() {
    final prompt = ChoosePrompt.fromMe(widget.me);
    return NightBoard(
      seats: NightSeat.seatsOf(widget.me),
      selfId: selfIn(widget.me),
      prompt: prompt,
      face: NightReport.fromMe(widget.me).you(prompt),
      countdown: const Countdown.held(14),
      onChoose: _choose,
    );
  }
}

/// What today's night falls over: the table, with the same friends at it.
class _TodaysTable extends StatelessWidget {
  const _TodaysTable(this.me);

  final Map<String, dynamic> me;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    ground: GroundKind.night,
    topArt: context.skin.art.table,
    topArtLayout: TopArtLayout.banner,
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.sm,
      children: [
        for (final seat in NightSeat.seatsOf(me))
          PaperCard(
            child: Text(seat.name, style: context.skin.typography.body),
          ),
      ],
    ),
    actions: [
      PrimaryButton(label: Words.forTest('Start game'), onPressed: () {}),
    ],
  );
}
