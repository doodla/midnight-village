import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../design_system/primitives/pending.dart' show RequestFailure;
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/foot_guard.dart';
import '../../../../design_system/feel/haptics.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/feel/sounds.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/furled_scroll.dart';
import '../../../../design_system/primitives/hanging_lantern.dart'
    show LanternEdge;
import '../../../../design_system/primitives/layered_art.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/screen_lantern.dart';
import '../../../../design_system/primitives/sky_stage.dart' show SkyHomeScope;
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/ground_scope.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_banner.dart';
import '../../domain/end_board.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/end_reveal.dart';
import '../../domain/end_story.dart';
import '../../domain/game_outcome.dart';
import '../../domain/outcome_view.dart' show endSeatsOf;
export 'end_board_window.dart' show EndBoardWindow;
export 'end_cards.dart' show EndMarksScope;
export 'end_foot.dart' show EndAct;

import 'end_board_window.dart';
import 'end_cards.dart' show EndMarksScope;
import 'end_foot.dart';
import 'end_words.dart';
import 'end_night.dart';
import 'end_night_foot.dart';
import 'end_own_line.dart';
import 'end_reveal.dart';
import 'stood_still.dart';
import '../shell/table_changes.dart' show TableChanges;

part 'end_board_sky.dart';

/// The end of the game, settled: a notice board in the village square at
/// dawn, lit by one lantern (docs/specs/frontend/end-board.md). The banner
/// says who was hanged and what that means for this phone's player; every
/// player's card is pinned on the board (winners larger and in the light, the
/// hanged with a black ribbon, the votes as name tags under the card they
/// chose); at the foot are the line about this player's own card, the scraps
/// and the one amber plaque. The board is the plan `planEndBoard` made: this
/// measures the words, gives the plan the room there is, and draws it. When
/// the board is taller than its window it scrolls between the fixed banner
/// (the roof its eave) and the fixed foot, opening where the hanged are in
/// view. No motion: the reveal and "What happened" are other pieces.
///
/// Built from the results alone (what this phone's player may see is exactly
/// what the results body gives), who this phone's player is ([viewerId]), and
/// who is host. Who wants another game and who has left ([marks]) are worn
/// on the cards and on this phone's "Play again"; they never move a card, so
/// the plan is not made again for them.
///
/// With [reveal] (the results arrived while this phone was in the game) the
/// board plays its reveal once (`revealOf`, section 8 of the spec): face down
/// in place, the hanged up big and stamped with the one knock, then every card
/// turned and the board settled. A touch anywhere settles it at once (the
/// controls work from the first frame); reduce motion or a screen reader gets
/// the settled board, faded in. Without [reveal] (opened late, a second view)
/// it is the settled board and nothing moves or vibrates.
///
/// "What happened" replays the night on the board itself ([EndNight]): the
/// sky turns to night, every card turns to the face it was dealt, and each
/// step of the night plays on a tap (a swipe left; a swipe right goes back),
/// its twine tied between the cards and its words on a slip on the board's
/// rail; the scrap becomes the way back, and the settled board comes back
/// exactly as it was. Nothing vibrates and nothing advances by itself.
class EndBoardView extends StatefulWidget {
  const EndBoardView({
    super.key,
    required this.outcome,
    required this.viewerId,
    required this.isHost,
    required this.hostName,
    this.onWhatHappened,
    required this.onPlayAgain,
    required this.onLeave,
    this.marks = EndMarks.none,
    this.onMark,
    this.busy,
    this.failure,
    this.onTryAgain,
    this.scrollController,
    this.reveal = false,
    this.stepTaught = false,
    this.onStepTaught,
    this.newGame = false,
    this.onStory,
  });

  final GameOutcome outcome;
  final int viewerId;
  final bool isHost;

  /// The host's name, while the host is at the table: a guest's "{host} deals
  /// next." (null: not said).
  final String? hostName;
  final VoidCallback? onWhatHappened;
  final VoidCallback onPlayAgain;
  final VoidCallback onLeave;

  /// The marks as they stand now, this phone's own tap on them.
  final EndMarks marks;

  /// A guest's "Play again": sets or clears their mark.
  final VoidCallback? onMark;

  /// The control whose request is on its way: it shows busy, and the others
  /// take no second request.
  final EndAct? busy;

  /// The last request did not work: its words on one line over the foot's
  /// controls, with "Try again" ([onTryAgain]) when it may be sent again.
  final RequestFailure? failure;
  final VoidCallback? onTryAgain;
  final ScrollController? scrollController;
  final bool reveal;

  /// This device has stepped through What happened before: no cue that the
  /// board goes on ([onStepTaught] is told the first time, to keep it).
  final bool stepTaught;
  final VoidCallback? onStepTaught;

  /// The host has played again: in What happened the banner says so
  /// ([StoryCopy.newGame]) until the next step. [onStory] is told as What
  /// happened opens and closes (the phone then goes where the table is).
  final bool newGame;
  final ValueChanged<bool>? onStory;

  @override
  State<EndBoardView> createState() => _EndBoardViewState();
}

class _EndBoardViewState extends State<EndBoardView>
    with TickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this);
  late final _driver = EndRevealDriver(_clock);
  late final _night = EndNight(vsync: this)
    ..story = endStoryOf(widget.outcome)
    ..cue = !widget.stepTaught
    ..turned = ((on) => widget.onStory?.call(on))
    ..taught = () => widget.onStepTaught?.call();

  String? get _newGameLine => switch (widget.hostName) {
    final host? => StoryCopy.newGame.fillIn([host]),
    null => null,
  };

  AnimationController? _fade;

  /// The reveal is over (or never was): the board is drawn settled.
  late var _settled = !widget.reveal;

  /// How many of the reveal's knocks have come.
  var _knocked = 0;
  EndBoardPlan? _revealed;

  @override
  void initState() {
    super.initState();
    _clock
      ..addListener(_onTick)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _settle();
      });
  }

  @override
  void didUpdateWidget(EndBoardView old) {
    super.didUpdateWidget(old);
    // By value: the same results fetched again change nothing.
    if (old.outcome != widget.outcome) {
      _night
        ..close()
        ..story = endStoryOf(widget.outcome);
    }
    final line = _newGameLine;
    if (widget.newGame && !old.newGame && line != null) _night.say(line);
  }

  /// The board is standing up in a change of screen: its reveal waits on
  /// its first frame until the change is over.
  var _arriving = false;

  /// The board stood up in a change of screen, face down, and was read as it
  /// stood: its reveal starts past its held beat, so nothing stands still
  /// between the change and the first card turning.
  var _stoodUp = false;

  late final _still = StoodStill([_clock, _night.clock]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = ChangeScope.maybeOf(context);
    final parted = scope?.change?.parted ?? false;
    final leaving = parted && scope!.leaving;
    _still.leaving = leaving;
    if (leaving) return;
    _arriving = parted;
    _stoodUp |= _arriving;
    if (!_arriving && _revealed != null && !_settled && !_clock.isAnimating) {
      _play();
    }
    final media = MediaQuery.of(context);
    _night.cut = media.disableAnimations || media.accessibleNavigation;
    if (_settled || _clock.isAnimating) return;
    if (media.disableAnimations || media.accessibleNavigation) {
      // The settled board, faded in (no motion of anything on it), and the
      // one knock as it shows.
      _fade ??= AnimationController(vsync: this, duration: Motion.quick)
        ..forward();
      _settled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _knock();
      });
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _night.dispose();
    _fade?.dispose();
    super.dispose();
  }

  /// A knock as each stamp lands (as the banner unrolls when nobody hangs).
  void _onTick() {
    final r = _driver.reveal;
    if (r == null) return;
    while (_knocked < r.knocks.length && _driver.now >= r.knocks[_knocked]) {
      _knock(landed: true);
    }
  }

  /// One of the reveal's knocks, through the `Haptics` seam: a thud for a
  /// death, a light one when nobody hangs.
  void _knock({bool landed = false}) {
    if (!widget.reveal || !mounted) return;
    _knocked++;
    final r = _driver.reveal;
    final thud = r?.thud ?? !deathsOf(endSeatsOf(widget.outcome)).nobody;
    thud ? Haptics.thud(context) : Haptics.light(context);
    if (_knocked == 1) Sounds.verdict(hanged: landed && thud);
  }

  /// The board settled before its time (a touch, a turned phone): the one
  /// knock, if none had come yet; the rest of the reveal is not played.
  void _settle() {
    if (_settled || !mounted) return;
    if (_knocked == 0) _knock();
    _still.done(_clock);
    setState(() => _settled = true);
  }

  /// The board is planned: the reveal's timeline is made once from it and the
  /// clock starts. A board planned again (a turned phone) settles.
  void _planned(EndBoardPlan plan) {
    if (_settled) return;
    if (_revealed != null) {
      if (!identical(plan, _revealed)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _settle();
        });
      }
      return;
    }
    _revealed = plan;
    final reveal = revealOf(plan);
    _driver.reveal = reveal;
    _clock.duration = reveal.total;
    if (!_arriving) _play();
  }

  void _play() {
    final reveal = _driver.reveal!;
    final held = _stoodUp
        ? reveal.spans.firstWhere((s) => s.kind == RevealBeat.hold).end
        : Duration.zero;
    unawaited(
      _clock.forward(from: held.inMicroseconds / reveal.total.inMicroseconds),
    );
  }

  (Object, double, double, List<String>)? _fit;
  (Object, EndBoardPlan)? _plan;
  EndBoardWindow? _board;
  (Object, double)? _least;
  final _own = OwnLinePlan();

  @override
  Widget build(BuildContext context) {
    final page = DressScope(
      dress: Dress.paper,
      child: FrameMark(
        child: Builder(
          builder: (context) => Scaffold(
            backgroundColor: ChangeScope.maybeOf(context)?.ground == null
                ? context.skin.night.ground
                : const Color(0x00000000),
            body: GroundScope(
              ground: GroundKind.night,
              child: ScreenLantern(child: LayoutBuilder(builder: _page)),
            ),
          ),
        ),
      ),
    );
    final fade = _fade;
    return EndNightScope(
      night: _night,
      child: EndMarksScope(
        marks: widget.marks,
        child: EndRevealScope(
          driver: _settled ? null : _driver,
          child: Listener(
            // A touch anywhere settles the reveal; it is no button of its own,
            // and the controls under it take the same touch.
            behavior: HitTestBehavior.translucent,
            onPointerDown: (down) {
              if (!FootGuard.dropped(down)) _settle();
            },
            child: fade == null
                ? page
                : FadeTransition(opacity: fade, child: page),
          ),
        ),
      ),
    );
  }

  /// "What happened": the reveal (if it plays) settles and the night falls;
  /// at night the same scrap goes back to the result.
  void _whatHappened() {
    _settle();
    if (_night.on) {
      _night.close();
    } else {
      _night.open();
      widget.onWhatHappened?.call();
    }
  }

  Widget _page(BuildContext context, BoxConstraints box) {
    final outcome = widget.outcome;
    final type = context.skin.typography;
    final direction = Directionality.of(context);
    final screen = Size(box.maxWidth, box.maxHeight);
    // The banner first: how tall its words are decides where the board starts.
    final banner = endBannerOf(outcome, widget.viewerId);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // Fitted once for this width and text size, not on every build.
    // Keyed on all it reads: a new payload or viewer is fitted again.
    final fitKey = (
      outcome,
      widget.viewerId,
      screen.width,
      scale,
      direction,
      type.screenTitle,
      widget.hostName,
    );
    BannerFit fitOf(List<String> forms, int minLines) => BannerSlice.fit(
      forms: forms,
      minLines: minLines,
      room: screen.width - 2 * BannerSlice.margin,
      style: type.screenTitle,
      direction: direction,
      scale: scale,
    );
    double heightOf(List<String> forms, int minLines) => BannerSlice.heightOf(
      fitOf(forms, minLines),
      type.screenTitle,
      direction,
    );
    // The banner keeps the room its tallest words need, the result's or a
    // line of the night's, so the board never moves when the words change.
    final (bannerHeight, bannerRoom, forms) = _fit?.$1 == fitKey
        ? (_fit!.$2, _fit!.$3, _fit!.$4)
        : () {
            final forms = banner.drawn((f) => fitOf(f, 2).lines.length);
            final h = heightOf(forms, 2);
            final story = _night.story;
            final room = [
              h,
              if (story != null)
                for (final line in [
                  StoryCopy.dealt,
                  ...story.steps.map((s) => s.line),
                  ?_newGameLine,
                ])
                  heightOf([line], 1),
            ].reduce(math.max);
            _fit = (fitKey, h, room, forms);
            return (h, room, forms);
          }();
    // Where the banner's words may start: under the phone's status bar and
    // the screen's lantern, for every line it may show. Kept as the fit is.
    final leastKey = (fitKey, MediaQuery.paddingOf(context).top);
    final least = _least?.$1 == leastKey
        ? _least!.$2
        : (_least = (
            leastKey,
            BannerSlice.leastTop(
              context,
              [
                ...forms,
                ...?_night.story?.steps.map((s) => s.line),
                StoryCopy.dealt,
                ?_newGameLine,
              ].join(' '),
            ),
          )).$2;
    final bannerTop = EndMetrics.bannerTopFor(screen.height, least: least);
    final boardTop = EndMetrics.boardTopFor(
      screen.height,
      bannerRoom,
      least: least,
    );
    final windowTop = boardTop - EndMetrics.roof;
    final own = _own.of(
      context,
      outcome: outcome,
      story: _night.story,
      viewerId: widget.viewerId,
      width: screen.width,
    );
    final nightMore = EndFootBand.lineCost(own, screen.height);
    final page = Stack(
      children: [
        Positioned.fill(
          child: EndSky(width: screen.width, band: boardTop + EndMetrics.roof),
        ),
        Positioned.fill(
          child: Column(
            children: [
              SizedBox(height: windowTop),
              Expanded(
                child: ChangePart(
                  name: ScreenPart.board,
                  child: LayoutBuilder(
                    builder: (context, window) => _window(
                      context,
                      screen: screen,
                      boardTop: boardTop,
                      view:
                          window.maxHeight -
                          EndMetrics.roof -
                          (_night.tallWindow ? nightMore : 0),
                      nightMore: nightMore,
                    ),
                  ),
                ),
              ),
              ChangePart(
                name: ScreenPart.foot,
                child: EndFootBand(
                  foot: EndFoot(
                    host: widget.isHost,
                    whatHappened: outcome.timeline != null,
                    hostName: widget.hostName,
                  ),
                  centre: outcome.result.centerCards,
                  screenHeight: screen.height,
                  own: own,
                  busy: widget.busy,
                  failure: widget.failure,
                  onTryAgain: widget.onTryAgain,
                  onWhatHappened: _whatHappened,
                  onPlayAgain: widget.onPlayAgain,
                  onLeave: widget.onLeave,
                  marked: widget.marks.marked(widget.viewerId),
                  onMark: widget.onMark,
                  newGame: widget.newGame,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: windowTop,
          child: ChangePart(
            name: ScreenPart.header,
            child: BoardRoof(width: screen.width),
          ),
        ),
        // A thread down to a middle card in the foot, over the board's lip.
        Positioned.fill(child: NightFootLinks(boardTop: boardTop)),
        Positioned(
          left: 0,
          right: 0,
          top: bannerTop,
          child: ChangePart(
            name: ScreenPart.header,
            child: LanternEdge(
              child: _unrolled(
                context,
                EndRead.banner.part(
                  _NightBanner(
                    day: BannerSlice.sentences(
                      forms: forms,
                      minLines: 2,
                      red: banner.red,
                    ),
                  ),
                ),
                width: screen.width,
                height: bannerHeight,
                // At rest the roll lies on the roof.
                restDrop: windowTop - bannerTop - FurledScroll.thickness,
              ),
            ),
          ),
        ),
      ],
    );
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        _night.scrolled.value = n.metrics.pixels;
        return false;
      },
      child: page,
    );
  }

  /// The board in its window, planned for the room the window has.
  Widget _window(
    BuildContext context, {
    required Size screen,
    required double boardTop,
    required double view,
    required double nightMore,
  }) {
    final type = context.skin.typography;
    final words = EndWords.of(context);
    // Planned once for this room and text size, not on every build; keyed on
    // everything the plan reads, so a changed payload, viewer or host is
    // planned again.
    final key = (
      widget.outcome,
      widget.viewerId,
      widget.isHost,
      widget.hostName,
      screen,
      boardTop,
      view,
      nightMore,
      words,
    );
    final kept = _plan;
    final plan = kept != null && kept.$1 == key
        ? kept.$2
        : planEndBoard(
            outcome: widget.outcome,
            viewerId: widget.viewerId,
            isHost: widget.isHost,
            hostName: widget.hostName,
            screen: screen,
            boardTop: boardTop,
            viewHeight: view,
            nightMore: nightMore,
            nameLine: words.line(type.name),
            roleLine: words.line(type.tag),
            wordLine: words.line(type.tag),
            wordLeast: words.least(type.tag),
            measure: words.measure,
          );
    _plan = (key, plan);
    _planned(plan);
    if (!identical(_night.laidOut.value, plan.atNight)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _night.laidOut.value = plan.atNight;
      });
    }
    // A change in the controls need not rebuild every card. The window
    // and its children listen to marks, reveal and night changes themselves.
    final board = _board;
    if (board == null ||
        !identical(board.plan, plan) ||
        !identical(board.scrollController, widget.scrollController)) {
      _board = EndBoardWindow(
        plan: plan,
        scrollController: widget.scrollController,
      );
    }
    return RepaintBoundary(child: EndRead.board.part(_board!));
  }
}
