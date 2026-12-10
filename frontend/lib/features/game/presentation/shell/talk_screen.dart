import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_story.dart';
import '../../../../design_system/night/story_plan.dart';
import '../../../../design_system/primitives/hold_to_reveal.dart';
import '../../../../design_system/primitives/name_tag.dart';
import '../../../../design_system/primitives/night_rail.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/sealed_note.dart';
import '../../../../design_system/primitives/sliced_art.dart';
import '../../../../design_system/primitives/square_foot.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/teach/learned_store.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'pending_names.dart';
import 'talk_square.dart';

/// 08 Talk, wired to the server: [TalkView] fed from `/me/` (with this
/// phone's taps on it), the clock counting to the stage's deadline
/// ([stageCountdown]: a second going by redraws the clock alone), "Ready to vote" sent through the game's outbox as a
/// toggle. The talk opens with My night sealed (owner, 29 November 2026:
/// "Hide it until I hold"); its results are acknowledged the first time it
/// is held. The talk ends
/// on the server (everyone ready, or its deadline); this screen never
/// decides it.
class TalkScreen extends ConsumerStatefulWidget {
  const TalkScreen({super.key, required this.game, required this.gameId});

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends ConsumerState<TalkScreen> {
  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  @override
  Widget build(BuildContext context) {
    final me = widget.game.me;
    return TalkView(
      me: me,
      clock: stageCountdown(
        _notifier,
        deadline: me.deadline,
        startedAt: me.stageStartedAt,
      ),
      // A toggle; taps in a row go out in order, the latest last.
      onReady: () => unawaited(_notifier.setReady(!(me.ready ?? false))),
      onMyNightSeen: () => unawaited(_notifier.acknowledgeNightResults()),
      notSent: widget.game.unsent.contains(OutboxLane.ready),
      onTryAgain: () => unawaited(_notifier.retry(OutboxLane.ready)),
      gone: PendingNames.goneOf(me, widget.game.presence),
    );
  }
}

/// 08 Talk as the square (the owner's choice, 23 November 2026): the clock
/// banner (the owner chose A on the board, 28 November 2026: "A. The banner
/// from the other screens (adds "The village wakes")"); on the board, the
/// deck in play (a tap or a hold on a pile opens the role; it alone scrolls
/// where it must), then "My night" sealed at the board's foot, its night
/// shown on the board, from the top, only while it is held ([MyNightPanel]);
/// on the cobbles every player as a name tag ([PendingNames], in seat order,
/// small on a phone too short for them full) on the rows over the one amber
/// "Ready to vote", which is "✓ Ready" once tapped, as done is everywhere,
/// tapped again to take it back, never locked. Who is not ready yet is on the
/// tags themselves: lifted and named while still to go, a green seal once
/// ready, yours too. Only where the server did not say who is pending are
/// the tags plain and the count under the button's words.
///
/// It takes plain data and callbacks: [me] is `/me/` with this phone's taps
/// on it (its own [GameMe.ready]).
class TalkView extends ConsumerStatefulWidget {
  const TalkView({
    super.key,
    required this.me,
    required this.clock,
    required this.onReady,
    this.onMyNightSeen,
    this.notSent = false,
    this.onTryAgain,
    this.gone = const {},
  });

  final GameMe me;

  /// The players who left while the table waited (`PendingNames.goneOf`).
  final Set<int> gone;

  /// What the clock counts down; null: the talk has no deadline (no number).
  final Countdown? clock;

  /// "Ready to vote" / "Ready ✓" tapped.
  final VoidCallback onReady;

  /// My night was shown (held, or activated by a screen reader).
  final VoidCallback? onMyNightSeen;

  /// The last ready tap got no answer: "Not sent." with [onTryAgain].
  final bool notSent;
  final VoidCallback? onTryAgain;

  @override
  ConsumerState<TalkView> createState() => _TalkViewState();
}

class _TalkViewState extends ConsumerState<TalkView> {
  /// The note is held (or shown to a screen reader).
  var _held = false;

  /// How many times the seal has stirred: once as the talk opens while the
  /// hold is not learned, then (until learned) on each tap too short to open
  /// it. Never the night: a role that woke and one that slept open alike.
  late var _stirs = _learned ? 0 : 1;

  /// The held night's panel, kept while the night is the same: a new `/me/`
  /// rebuilds this screen, and the very same widget is not built again (nor
  /// its picture laid out, nor repainted).
  MyNightPanel? _panel;

  Widget _panelOf(GameMe me) {
    final story = NightStory.of(me.report);
    if (_panel?.story != story) _panel = MyNightPanel(story: story);
    return _panel!;
  }

  bool get _learned => ref.read(learnedCuesProvider).contains(Cue.myNight);

  void _shown(bool shown) {
    setState(() => _held = shown);
    if (shown) widget.onMyNightSeen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final least = math.max(
      context.skin.parts.squareLeastBoard,
      math.max(
            NightRail.leastHeightOf(context, me.deck),
            _storyLeastOf(context, me),
          ) +
          _besideOf(context),
    );
    return ScreenFrame(
      ground: GroundKind.night,
      dress: Dress.paper,
      bleed: true,
      topSlot: ClockBanner(title: TalkCopy.headline, countdown: widget.clock),
      fitsHeight: true,
      minBodyHeight: least,
      foot: Builder(
        builder: (context) => _foot(context, me, _sizeOf(context, me, least)),
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          assert(_asReckoned(context, me, box.maxHeight, least));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ChangePart(
                  name: ScreenPart.board,
                  child: BoardFrame(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _boardAndRail(context, me, box.maxHeight),
                        ),
                        const SizedBox(height: Space.sm),
                        Center(child: _note(me, pressed: _held)),
                        const SizedBox(height: Space.md),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// The body's height the deck and the rail do not get: the board's frame
  /// (08 is always dressed in paper), and the note with the gaps round it.
  /// The body keeps the rail's least over it, so held, its "You" tag is
  /// never cut.
  static double _besideOf(BuildContext context) =>
      BoardFrame.ends.vertical +
      Space.sm +
      SealedNote.heightOf(context, context.skin.typography.buttonLabel) +
      Space.md;

  /// The least room held My night takes: its slip whole, at the width it
  /// has beside the night order, so scrolled to its end the slip is all in
  /// view.
  static double _storyLeastOf(BuildContext context, GameMe me) {
    final page = MediaQuery.sizeOf(context);
    final width =
        math.min(page.width, ScreenFrame.maxWidth) -
        BoardFrame.ends.horizontal -
        NightRail.widthOf(context, me.deck);
    return StoryPlan.slipOf(context, NightStory.of(me.report), width).height +
        2 * Space.sm;
  }

  /// The one size of the tags on the cobbles: full where the board keeps
  /// more than its [least] under them drawn full, else small. Reckoned from
  /// the page before anything is laid out, so the tags open at their size
  /// and only a finished player slides them; a notice is not counted, so
  /// coming or going it resizes no tag.
  static TagSize _sizeOf(BuildContext context, GameMe me, double least) =>
      _bodyAt(context, me, TagSize.full) > least ? TagSize.full : TagSize.small;

  /// The body's height on this page with the tags at [size] and no notice.
  static double _bodyAt(BuildContext context, GameMe me, TagSize size) {
    final page = MediaQuery.sizeOf(context);
    final width = math.min(page.width, ScreenFrame.maxWidth) - 2 * Space.gutter;
    final foot = SquareFoot.heightOf(
      context,
      tags: PendingNames.roomAcross(
        context,
        me,
        width,
        size: size,
        always: true,
      ),
      action: PrimaryButton.leastFor(context, [
        _label(me),
      ], detail: !PendingNames.shows(me)).height,
    );
    return page.height -
        ClockBanner.heightOf(context, TalkCopy.headline) -
        foot;
  }

  /// Whether the [body] laid out is the one [_sizeOf] reckoned (a notice
  /// aside): where it is not, the reckoning has drifted from the parts and
  /// the tags would open at the wrong size.
  bool _asReckoned(BuildContext context, GameMe me, double body, double least) {
    if (widget.notSent && widget.onTryAgain != null) return true;
    final reckoned = math.max(
      least,
      _bodyAt(context, me, _sizeOf(context, me, least)),
    );
    if ((reckoned - body).abs() < 0.5) return true;
    throw FlutterError(
      'TalkScreen: the body is $body tall, the tags were sized for '
      '$reckoned. Fix: keep ClockBanner.heightOf, SquareFoot.heightOf and '
      'PrimaryButton.leastFor true to what they draw.',
    );
  }

  /// The deck, and the night order beside it where it fits; held, My night
  /// takes the deck's place, the order beside it. [body] is the body's
  /// height, to check [_besideOf] by.
  Widget _boardAndRail(BuildContext context, GameMe me, double body) =>
      LayoutBuilder(
        builder: (context, box) {
          assert(
            (body - box.maxHeight - _besideOf(context)).abs() < 0.5,
            'TalkScreen: the note and the frame take '
            '${body - box.maxHeight}, not ${_besideOf(context)}. Fix: keep '
            '_besideOf true to the body.',
          );
          final rail = NightRail.widthOf(context, me.deck);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _held ? _panelOf(me) : SquareBoard(deck: me.deck),
              ),
              if (SquareBoard.drawsRail(
                context,
                deck: me.deck,
                room: box.biggest,
                rail: rail,
                held: _held,
              ))
                NightRail(deck: me.deck, you: _held ? me.dealt : null),
            ],
          );
        },
      );

  /// The sealed note: held, the night shows on the board.
  Widget _note(GameMe me, {required bool pressed}) {
    final mine = me.seats.where((s) => s.id == me.playerId).firstOrNull;
    final note = HoldToReveal(
      away: true,
      target: TalkCopy.myNight,
      face: me.report.myNight,
      onRevealChanged: _shown,
      onRevealed: () =>
          unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.myNight)),
      cover: GestureDetector(
        // A tap too short to open it: until it is learned, the seal stirs.
        // Not a semantic tap: a screen reader shows the night through
        // HoldToReveal's own action, with no second, unnamed target here.
        excludeFromSemantics: true,
        onTap: () {
          if (!_learned) setState(() => _stirs++);
        },
        child: ExcludeSemantics(
          child: SealedNote(
            label: TalkCopy.myNight,
            token: mine?.token,
            pressed: pressed,
            stir: _stirs,
          ),
        ),
      ),
    );
    return ChangePart(name: ScreenPart.note, child: note);
  }

  /// What the button says.
  static Words _label(GameMe me) =>
      (me.ready ?? false) ? CommonCopy.readyDone : TalkCopy.readyToVote;

  /// On the cobbles: the tags, and under them the one button, with the
  /// count under its words where the tags do not say it.
  Widget _foot(BuildContext context, GameMe me, TagSize size) {
    final progress = me.progress;
    final ready = me.ready ?? false;
    final count = progress == null || PendingNames.shows(me)
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    final button = ready
        ? PrimaryButton.on(
            label: _label(me),
            detail: count,
            roomForDetail: !PendingNames.shows(me),
            onPressed: widget.onReady,
          )
        : PrimaryButton(
            label: _label(me),
            detail: count,
            roomForDetail: !PendingNames.shows(me),
            onPressed: widget.onReady,
          );
    return SquareFoot(
      notice: widget.notSent && widget.onTryAgain != null
          ? Notice(
              message: BannerCopy.notSent,
              action: BannerCopy.tryAgain,
              onAction: widget.onTryAgain,
            )
          : null,
      tags: PendingNames(me, gone: widget.gone, always: true, size: size),
      action: button,
    );
  }
}
