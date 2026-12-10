import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_story.dart';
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
import '../../../../design_system/skin/end_art.dart';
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
/// where it must), then every player as a name tag pinned under it
/// ([PendingNames], in seat order, small on a phone too short for them
/// full), then "My night" sealed at the board's foot, its night shown on the
/// board, from the top, only while it is held ([MyNightPanel]); on the
/// cobbles the one amber "Ready to vote", "Ready ✓" in navy once tapped,
/// tapped again to take it back, never locked. Who is not ready yet is on the
/// tags themselves: lifted and named while still to go, a green seal once
/// ready. Only where the server did not say who is pending are the tags
/// plain and the count under the button's words.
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
    return ScreenFrame(
      ground: GroundKind.night,
      dress: Dress.paper,
      bleed: true,
      topSlot: ClockBanner(title: TalkCopy.headline, countdown: widget.clock),
      fitsHeight: true,
      minBodyHeight: _least(context, me, TagSize.small),
      foot: _foot(context, me),
      body: LayoutBuilder(
        builder: (context, box) {
          final size = PendingNames.sizeIn(
            box.maxHeight,
            (size) => _least(context, me, size),
          );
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
                        Expanded(child: _boardAndRail(context, me, size)),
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

  static double _least(BuildContext context, GameMe me, TagSize size) =>
      PendingNames.leastBody(
        context,
        me,
        size: size,
        always: true,
        beside: _railLeast(context, me),
        rail: NightRail.widthOf(context, me.deck),
      );

  /// The deck over the tags. The night order stands beside the deck where
  /// it keeps its least there with the tags across the board's whole width
  /// under both; where it would not, it runs beside the tags too. Held, My
  /// night takes the deck's place and the tags' (the whole night in view
  /// on a short phone too), the order beside it; let go, the tags are back
  /// where they were, so holding it never moves a name.
  Widget _boardAndRail(
    BuildContext context,
    GameMe me,
    TagSize size,
  ) => LayoutBuilder(
    builder: (context, box) {
      final rail = NightRail.widthOf(context, me.deck);
      double tagsAcross(double width) =>
          Space.sm +
          PendingNames.roomAcross(context, me, width, size: size, always: true);
      final whole = tagsAcross(box.maxWidth - 2 * Space.sm);
      final under =
          rail == 0 ||
          box.maxHeight - whole >= NightRail.leastHeightOf(context, me.deck);
      final tags = under
          ? whole
          : tagsAcross(box.maxWidth - rail - 2 * Space.sm);
      final drawn = SquareBoard.drawsRail(
        context,
        deck: me.deck,
        room: Size(box.maxWidth, math.max(0, box.maxHeight - tags)),
        rail: rail,
        held: _held,
      );
      final side = Space.sm + (under || drawn ? 0 : rail / 2);
      final Widget names = _held
          ? SizedBox(height: tags)
          : Padding(
              padding: EdgeInsets.fromLTRB(side, Space.sm, side, 0),
              child: ChangePart(
                name: ScreenPart.tag,
                child: PendingNames(
                  me,
                  gone: widget.gone,
                  always: true,
                  size: size,
                ),
              ),
            );
      final Widget board = _held
          ? const SizedBox()
          : SquareBoard(deck: me.deck);
      final order = NightRail(deck: me.deck, you: _held ? me.dealt : null);
      final layout = under
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: board),
                      if (drawn) order,
                    ],
                  ),
                ),
                names,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: board),
                      names,
                    ],
                  ),
                ),
                if (drawn) order,
              ],
            );
      if (!_held) return layout;
      return Stack(
        children: [
          Positioned.fill(child: layout),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            right: rail,
            child: _panelOf(me),
          ),
        ],
      );
    },
  );

  /// The board with the night order at its least beside the deck and the
  /// tags: the rail, the note, the gaps round it, the frame.
  static double _railLeast(BuildContext context, GameMe me) {
    final rail = NightRail.leastHeightOf(context, me.deck);
    if (rail == 0) return 0;
    return SliceArt.frame.ends.vertical +
        rail +
        Space.sm +
        SealedNote.heightOf(context, context.skin.typography.buttonLabel) +
        Space.md;
  }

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

  /// On the cobbles: the one button, with the count under its words where
  /// the tags on the board do not say it.
  Widget _foot(BuildContext context, GameMe me) {
    final progress = me.progress;
    final ready = me.ready ?? false;
    final count = progress == null || PendingNames.shows(me)
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    final button = ready
        ? PrimaryButton.on(
            label: CommonCopy.readyDone,
            detail: count,
            roomForDetail: true,
            onPressed: widget.onReady,
          )
        : PrimaryButton(
            label: TalkCopy.readyToVote,
            detail: count,
            roomForDetail: true,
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
      action: button,
    );
  }
}
