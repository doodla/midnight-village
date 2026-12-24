import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/feel/phase_change.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/faces/held_face.dart';
import '../../../../design_system/primitives/clock_banner.dart';
import '../../../../design_system/primitives/face_down_card.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/paper_flip.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/skin_choice.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/teach/teach_once.dart';
import '../../../../design_system/teach/teaching_hold.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'waiting_tags.dart';
import 'waits.dart';

/// 04 from its first frame: its wait until [game] is here ([CardWait]), then
/// the card ([YourCardScreen]) in the same frame.
class LookStage extends StatefulWidget {
  const LookStage({
    super.key,
    required this.game,
    required this.gameId,
    required this.failing,
    required this.onRetry,
  });

  final LiveGame? game;
  final String gameId;
  final bool failing;
  final VoidCallback onRetry;

  @override
  State<LookStage> createState() => _LookStageState();
}

class _LookStageState extends State<LookStage> {
  final _frame = GlobalKey();

  @override
  Widget build(BuildContext context) => switch (widget.game) {
    null => CardWait(
      frame: _frame,
      failing: widget.failing,
      onRetry: widget.onRetry,
    ),
    final game => YourCardScreen(
      frame: _frame,
      game: game,
      gameId: widget.gameId,
    ),
  };
}

/// 04 Your card (first-time play spec, section 3, the look stage): the dealt
/// card face down, as large as the screen allows; holding it shows the role
/// text ([GameMe.report]'s card) for as long as it is held; "Ready" is locked
/// until the card has been turned on this phone in this stage (a tap on it
/// replays the hold cue), then sends `ready` through the game's outbox and
/// rests as a check and how many are ready. Until then the count is under the
/// button's words; under the button, who the table still waits on: a small tag
/// with the hourglass for each player still to look ([WaitingTags]; none where
/// the server did not say who). Their room is kept from the start, so the card
/// is one size all through the stage and the button is in one place. The time
/// left (the table's `card_look_seconds`, by the server's deadline) is on the
/// clock banner in every state; a `/me/` with no deadline draws no number (the
/// server has none: a table set to 0 has no look stage).
///
/// While held, the card turns over where it is (a friendly game: no popup,
/// no moving it out from under the thumb). While it is held its face comes
/// down to the button, and where the tags leave it too low to read (a small
/// phone, a big table) over their room (`HoldToReveal.reach`). The card has
/// the screen's foot to itself on every phone: the button and the tags fade
/// out as it turns and take no press, and are back the moment it is let go;
/// nothing on the page moves.
///
/// A phone that restarts in the look stage reads its own `ready` from `/me/`:
/// ready, it opens so. Not yet, but it had seen its card: this
/// device remembers the stage it was seen in ([lookedPrefix], one key, the
/// latest stage, by player), so "Ready" is open again without another
/// hold. The stage
/// ends on the server (everyone ready, or its backstop); this screen never
/// decides it.
class YourCardScreen extends ConsumerStatefulWidget {
  const YourCardScreen({
    super.key,
    required this.game,
    required this.gameId,
    this.dress,
    this.frame,
  });

  /// How the screen is dressed (`ScreenFrame.dress`; null: as the screen
  /// above it).
  final Dress? dress;

  /// The frame's own key: the screen's wait (`CardWait`) under the same one
  /// hands its frame and village over, not built again (`LookStage`).
  final GlobalKey? frame;

  /// Where this device keeps the look stage its card was seen in
  /// (`DevicePreferences`, beside the learned cues).
  static const lookedPrefix = 'mv.looked.v1.';

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<YourCardScreen> createState() => _YourCardScreenState();
}

class _YourCardScreenState extends ConsumerState<YourCardScreen> {
  final _replay = CueReplay();
  final _tags = TagPlanner();

  /// The stage in which this phone held its card for a reveal that counts.
  String? _revealedIn;

  /// The card's face is up: the screen's foot gives way to it.
  var _held = false;

  @override
  void initState() {
    super.initState();
    unawaited(_recall());
  }

  /// The flag for [me]'s stage, by player (the `/debug` toolbar plays
  /// several on one device) and stage; never the role.
  static String _flag(GameMe me) =>
      '${YourCardScreen.lookedPrefix}${me.playerId}.${me.stage}';

  /// A reveal this device made in this stage before a restart.
  Future<void> _recall() async {
    final me = widget.game.me;
    if (me.stage == null) return;
    final seen = await ref
        .read(devicePreferencesProvider)
        .readFlags(YourCardScreen.lookedPrefix);
    if (mounted && seen.contains(_flag(me))) {
      setState(() => _revealedIn ??= me.stage);
    }
  }

  Future<void> _remember(GameMe me) async {
    if (me.stage == null) return;
    final preferences = ref.read(devicePreferencesProvider);
    await preferences.clearFlags(YourCardScreen.lookedPrefix);
    await preferences.setFlag(_flag(me));
  }

  @override
  void dispose() {
    _replay.dispose();
    super.dispose();
  }

  LiveGameNotifier get _notifier =>
      ref.read(liveGameProvider(widget.gameId).notifier);

  @override
  Widget build(BuildContext context) => DressScope(
    dress: widget.dress ?? Dress.paper,
    child: Builder(builder: _screen),
  );

  Widget _screen(BuildContext context) {
    final me = widget.game.me;
    final unsent = widget.game.unsent.contains(OutboxLane.ready);
    return ScreenFrame(
      key: widget.frame,
      ground: GroundKind.night,
      topScene: LayeredSceneId.nightVillage,
      topArtLayout: TopArtLayout.backdrop,
      fitsHeight: true,
      bodyOver: true,
      topSlot: ClockBanner(
        title: CardCopy.headline,
        countdown: stageCountdown(
          _notifier,
          deadline: me.deadline,
          startedAt: me.stageStartedAt,
        ),
      ),
      // The card takes the whole room between the title and the foot (the
      // face's portrait is as large as that allows); it is the screen's
      // board, which stands first at the nightfall.
      body: LayoutBuilder(
        builder: (context, room) => Center(
          child: ChangePart(
            name: ScreenPart.board,
            child: _card(
              me,
              math.min(room.maxWidth, HeldFace.maxWidth),
              room.maxHeight,
              _reach(context, me, room),
            ),
          ),
        ),
      ),
      actions: [_foot(context, me, unsent: unsent)],
    );
  }

  /// The button and the tags, out of sight and out of a finger's reach while
  /// the card is held. A screen reader keeps them and can press them: its card
  /// stays up until it is put down, and in a browser nothing says it moved on.
  Widget _foot(BuildContext context, GameMe me, {required bool unsent}) =>
      _OutOfReach(
        when: _held,
        child: AnimatedOpacity(
          opacity: _held ? 0 : 1,
          duration: Motion.within(
            context,
            _held ? PaperFlip.turn : PaperFlip.turnBack,
          ),
          alwaysIncludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _actionGap,
            children: [
              if (unsent) _notSent(),
              _button(me),
              if (WaitingTags.shows(me)) WaitingTags(me, planner: _tags),
            ],
          ),
        ),
      );

  static const _actionGap = Space.xs;

  /// How far the held card comes down: to the button, and into its room and the
  /// tags' where the room above is too low to read a role in; never past them.
  double _reach(BuildContext context, GameMe me, BoxConstraints room) {
    const toButton = ScreenFrame.overActions;
    final lacks = HeldFace.readable(context) - room.maxHeight;
    if (lacks <= toButton || !WaitingTags.shows(me)) return toButton;
    final tags = WaitingTags.heightOf(context, me, _tags, room.maxWidth);
    return math.min(lacks, toButton + Sizes.finger + _actionGap + tags);
  }

  Widget _notSent() => Notice(
    message: BannerCopy.notSent,
    action: BannerCopy.tryAgain,
    onAction: () => unawaited(_notifier.retry(OutboxLane.ready)),
  );

  /// The card the night board's "You" is carried from (`CardFlight`), face
  /// down whatever is up as it goes.
  Widget _card(GameMe me, double width, double height, double reach) =>
      CardFlightFrom(
        tag: CardFlightTag.own,
        child: TeachingHold(
          target: CardCopy.headline,
          face: me.report.card,
          replay: _replay,
          inPlace: true,
          reach: reach,
          onRevealChanged: (shown) {
            if (mounted) setState(() => _held = shown);
          },
          onRevealed: () {
            if (_revealedIn != me.stage) unawaited(_remember(me));
            if (mounted) setState(() => _revealedIn = me.stage);
          },
          cover: (teaching) => FaceDownCard(
            size: FaceDownSize.hero,
            cardWidth: width,
            cardHeight: height,
            hold: teaching,
          ),
        ),
      );

  Widget _button(GameMe me) {
    final progress = me.progress;
    final count = progress == null
        ? null
        : CommonCopy.progress.fill({'d': progress.done, 'n': progress.needed});
    if (me.ready ?? false) {
      return PrimaryButton.done(
        label: count ?? CommonCopy.readyDone,
        roomForDetail: true,
        size: ButtonSize.large,
      );
    }
    if (_revealedIn != me.stage) {
      return PrimaryButton.locked(
        label: CardCopy.readyLocked,
        detail: count,
        roomForDetail: true,
        onLockedTap: _replay.replay,
        size: ButtonSize.large,
      );
    }
    return PrimaryButton(
      label: CardCopy.ready,
      detail: count,
      roomForDetail: true,
      onPressed: () => unawaited(_notifier.setReady(true)),
      size: ButtonSize.large,
    );
  }
}

/// No finger reaches [child] while [when]; a screen reader still can, which
/// [IgnorePointer] would refuse too.
class _OutOfReach extends SingleChildRenderObjectWidget {
  const _OutOfReach({required this.when, required super.child});

  final bool when;

  @override
  _RenderOutOfReach createRenderObject(BuildContext context) =>
      _RenderOutOfReach()..when = when;

  @override
  void updateRenderObject(BuildContext context, _RenderOutOfReach box) =>
      box.when = when;
}

class _RenderOutOfReach extends RenderProxyBox {
  bool when = false;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !when && super.hitTest(result, position: position);
}
