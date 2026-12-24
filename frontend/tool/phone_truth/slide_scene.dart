import 'dart:async';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/art_ahead.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import 'scripted_server.dart';

/// One of the app's own screens slides in as one over the app's vote:
/// `talk-change` and `end-change` build it at the change, `talk-ready` and
/// `end-ready` had it built, laid out and drawn beside the screen, so the
/// change only moves it. Its pictures are decoded before, as in a game, its
/// clock stands still and its first-time cues are learned: nothing moves but
/// the slide. (The app itself folds a screen's parts up; it slides none.)
class SlideScene extends ConsumerWidget {
  const SlideScene(this.scene, this.game, {super.key, required this.said});

  final String scene;
  final Json game;

  /// Hears `slide` as it starts, and `over` with how long each frame's build,
  /// layout and paint took, in ms.
  final void Function(String step, [List<double> frames]) said;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultAssetBundle(
    bundle: appAssets,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ref.watch(appThemeProvider),
      home: GroundScope(ground: GroundKind.night, child: _Slide(this)),
    ),
  );

  Json _at(String step) => (game['script'] as List).cast<Json>().firstWhere(
    (item) => item['say'] == step,
  );

  GameMe _me(String step) => GameMe.fromJson(_at(step)['me'] as Json);

  static const _clock = Countdown.held(180, share: 0.6);

  Widget get _under =>
      VoteView(me: _me('vote'), clock: _clock, onPick: (_) {}, onLock: (_) {});

  Widget get _coming {
    if (scene.startsWith('talk')) {
      return TalkView(me: _me('talk'), clock: _clock, onReady: () {});
    }
    final me = _me('end');
    return EndBoardView(
      outcome: GameOutcome.fromJson(_at('end')['results'] as Json),
      viewerId: me.playerId,
      isHost: me.isHost,
      hostName: me.seats.where((seat) => seat.id == me.hostId).first.name,
      stepTaught: true,
      onPlayAgain: () {},
      onLeave: () {},
    );
  }
}

class _Slide extends ConsumerStatefulWidget {
  const _Slide(this.scene);

  final SlideScene scene;

  @override
  ConsumerState<_Slide> createState() => _SlideState();
}

class _SlideState extends ConsumerState<_Slide>
    with SingleTickerProviderStateMixin {
  static const _settles = Duration(seconds: 5);
  static const _told = Duration(seconds: 2);

  late final _slide = AnimationController(vsync: this, duration: Motion.scene);
  late final _place = _slide
      .drive(CurveTween(curve: Motion.curve))
      .drive(Tween(begin: const Offset(1, 0), end: Offset.zero));
  late final Widget _under = widget.scene._under;
  Widget? _coming;

  @override
  void initState() {
    super.initState();
    if (widget.scene.scene.endsWith('ready')) _coming = widget.scene._coming;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_play()));
  }

  Future<void> _play() async {
    final cues = ref.read(learnedCuesProvider.notifier);
    for (final cue in Cue.values) {
      await cues.learn(cue);
    }
    if (!mounted) return;
    await precacheArt(
      ArtAhead.talk(
        widget.scene._me('talk'),
        context.skin,
        WerewolfPortrait.fallback,
      ),
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
    await Future<void>.delayed(_settles);
    final frames = <double>[];
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final FrameTiming(:buildDuration) in timings) {
        frames.add(buildDuration.inMicroseconds / 1000);
      }
    });
    widget.scene.said('slide');
    setState(() => _coming ??= widget.scene._coming);
    await _slide.forward();
    await Future<void>.delayed(_told);
    widget.scene.said('over', frames);
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RepaintBoundary(child: _under),
      if (_coming case final coming?)
        SlideTransition(
          position: _place,
          child: RepaintBoundary(child: coming),
        ),
    ],
  );
}
