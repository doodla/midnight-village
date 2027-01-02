import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/layout/set_words.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/faces/held_face.dart';
import '../../../../design_system/faces/reading_time.dart';
import '../../../../design_system/primitives/face_down_card.dart';
import '../../../../design_system/primitives/face_up.dart';
import '../../../../design_system/primitives/foot_row.dart';
import '../../../../design_system/primitives/paper_flip.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/primary_button_words.dart';
import '../../../../design_system/primitives/sent_tap.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/skin_choice.dart';
import '../../../../design_system/teach/teach_once.dart';
import '../../../../design_system/teach/learned_store.dart';
import '../../../../design_system/teach/teaching_hold.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'card_frame.dart';
import 'lane_tap.dart';
import 'waiting_tags.dart';

/// 04 Your card (first-time play spec, section 3, the look stage): the dealt
/// card face down, as large as the screen allows; holding it shows the role
/// text ([GameMe.report]'s card) for as long as it is held; "Ready" is locked
/// until the card has been turned on this phone in this stage (a tap on it
/// replays the hold cue), then sends `ready` through the game's outbox: it
/// stays down until the server has it (lost, it says "Try again"), and for
/// good once it has: the same paper, darker, with a check, and the title says
/// what is next. How many are ready is under the
/// button's words; under the button, who the table still waits on: a small tag
/// with the hourglass for each player still to look ([WaitingTags]; none where
/// the server did not say who). Their room is kept from the start, so the card
/// is one size all through the stage and the button is in one place; where
/// they would leave the card too low, they scroll ([leastCard]). The time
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
  });

  /// How the screen is dressed (`ScreenFrame.dress`; null: as the screen
  /// above it).
  final Dress? dress;

  /// Where this device keeps the look stage its card was seen in
  /// (`DevicePreferences`, beside the learned cues).
  static const lookedPrefix = 'mv.looked.v1.';

  /// The card is never lower than this for the tags' sake: it is what the
  /// screen is for, and without it there is no "Ready".
  static const leastCard = 160.0;

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<YourCardScreen> createState() => _YourCardScreenState();
}

class _YourCardScreenState extends ConsumerState<YourCardScreen>
    with SentTap, LaneTap {
  final _replay = CueReplay();

  /// A tap turned the card over: it lies down again by itself once it was
  /// read, or at the next tap. A hold on it takes it from there.
  var _open = false;
  Timer? _covers;

  /// It has just covered itself: a touch now was meant for it, not for the
  /// button that came back under it nor the settings' cog beside that, which
  /// stays away as for a face that is up ([lateTouch]).
  var _justCovered = false;
  FacesUpNow? _faces;

  void _late(bool late) {
    _faces?.tell(this, up: late);
    setState(() => _justCovered = late);
  }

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

  void _looked(GameMe me) {
    if (_revealedIn != me.stage) unawaited(_remember(me));
    if (mounted) setState(() => _revealedIn = me.stage);
  }

  void _shows(bool shown) {
    void show() {
      if (!mounted) return;
      setState(() {
        _held = shown;
        if (!shown) _open = false;
      });
    }

    if (!shown && !_justCovered) _covers?.cancel();
    // The face hides in a build when [_open] is taken away.
    SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks
        ? SchedulerBinding.instance.addPostFrameCallback((_) => show())
        : show();
  }

  void _tapped(GameMe me) {
    if (_justCovered) return;
    _covers?.cancel();
    setState(() => _open = !_open);
    if (!_open) return;
    _looked(me);
    unawaited(ref.read(learnedCuesProvider.notifier).learn(Cue.hold));
    if (MediaQuery.accessibleNavigationOf(context)) return;
    _covers = Timer(
      me.report.card.readingTime(MediaQuery.textScalerOf(context)),
      () {
        if (!mounted) return;
        _open = false;
        _late(true);
        _covers = Timer(lateTouch, () {
          if (mounted) _late(false);
        });
      },
    );
  }

  bool _slowTap(GameMe me) {
    if (_open) return false;
    _tapped(me);
    return _open;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _faces = FacesUp.of(context);
  }

  @override
  void dispose() {
    _faces?.tell(this, up: false);
    _covers?.cancel();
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

  static Words _title(GameMe me) =>
      me.ready ?? false ? CardCopy.nightNext : CardCopy.headline;

  Widget _screen(BuildContext context) {
    final me = widget.game.settledMe;
    final frame = CardFrame(
      title: _title(me),
      countdown: stageCountdown(
        _notifier,
        deadline: me.deadline,
        startedAt: me.stageStartedAt,
      ),
      // The card takes the whole room between the title and the foot (the
      // face's portrait is as large as that allows); it is the screen's
      // board, which stands first at the nightfall.
      board: (context, room) => _card(
        me,
        math.min(room.maxWidth, HeldFace.maxWidth),
        room.maxHeight,
        _reach(context, me, room),
      ),
      actionGap: _actionGap,
      actions: [_whileUp(context, _button(me))],
      underActions: WaitingTags.shows(me)
          ? _whileUp(
              context,
              WaitingTags(
                me,
                planner: _tags,
                most: _tagsMost(context, me),
                under: CardFrame.underFoot(context),
              ),
            )
          : null,
    );
    // A tap opened the card: the next one puts it down, wherever it lands.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: _open ? () => _tapped(me) : null,
      child: frame,
    );
  }

  /// The button and the tags, out of sight and out of a finger's reach while
  /// the card is held. A screen reader keeps them and can press them: its card
  /// stays up until it is put down, and in a browser nothing says it moved on.
  Widget _whileUp(BuildContext context, Widget child) => _OutOfReach(
    when: _held || _justCovered,
    child: AnimatedOpacity(
      opacity: _held ? 0 : 1,
      duration: Motion.within(
        context,
        _held ? PaperFlip.turn : PaperFlip.turnBack,
      ),
      alwaysIncludeSemantics: true,
      child: child,
    ),
  );

  /// The button sinks into this air and stays there: more of it than its own
  /// edge and the rough of two papers, so it never touches a name.
  static const _actionGap = Space.md;

  /// The room across for the tags: the phone's column, right of the cog.
  static double _tagsWidth(BuildContext context) =>
      math.min(MediaQuery.sizeOf(context).width, ScreenFrame.maxWidth) -
      FootRow.words -
      FootRow.edge;

  /// As [PrimaryButton] makes itself: its two lines and the paper round them.
  static double _buttonHeight(BuildContext context) {
    final type = context.skin.typography;
    double line(TextStyle style) =>
        SetWords.of(context, CardCopy.ready, style).height;
    final label = type.buttonLabelLarge;
    return math.max(
      ButtonSize.large.primaryHeight,
      math.max(line(label), ButtonWords.markOf(context, label)) +
          line(type.caption) +
          Space.sm * 2,
    );
  }

  static double _tagsMost(BuildContext context, GameMe me) =>
      CardFrame.footMost(
        context,
        title: _title(me),
        least: YourCardScreen.leastCard,
      ) -
      _buttonHeight(context) -
      _actionGap;

  /// How far the held card comes down: over the button's top edge, which is
  /// out of sight then, and into its room (its two lines), the tags' and the
  /// margin under them where the room above is too low to read a role in; as
  /// clear of the screen's edge as a face over the night board.
  double _reach(BuildContext context, GameMe me, BoxConstraints room) {
    final tight = CardFrame.tight(context);
    final toButton = tight ? Space.xs : ScreenFrame.overActions;
    final lacks = HeldFace.readable(context) - room.maxHeight;
    final overEdge = toButton + Space.xs;
    if (lacks <= overEdge || !WaitingTags.shows(me)) return overEdge;
    final tags = WaitingTags.heightOf(
      context,
      me,
      _tags,
      _tagsWidth(context),
      most: _tagsMost(context, me),
      under: CardFrame.underFoot(context),
    );
    final margin = tight ? 0.0 : Space.screenBottom - Space.sm;
    return math.min(
      lacks,
      toButton + _buttonHeight(context) + _actionGap + tags + margin,
    );
  }

  /// The card the night board's "You" is carried from (`CardFlight`), face
  /// down whatever is up as it goes.
  Widget _card(GameMe me, double width, double height, double reach) =>
      CardFlightFrom(
        tag: CardFlightTag.own,
        child: GestureDetector(
          onTap: () => _tapped(me),
          excludeFromSemantics: true,
          child: TeachingHold(
            target: CardCopy.headline,
            face: me.report.card,
            replay: _replay,
            inPlace: true,
            reach: reach,
            open: _open,
            onSlowTap: () => _slowTap(me),
            onRevealChanged: _shows,
            onRevealed: () => _looked(me),
            cover: (teaching) => FaceDownCard(
              size: FaceDownSize.hero,
              cardWidth: width,
              cardHeight: height,
              hold: teaching,
            ),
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
        label: CardCopy.ready,
        detail: count,
        roomForDetail: true,
        stays: true,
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
    final tap = laneTap(widget.game, OutboxLane.ready);
    return PrimaryButton(
      label: CardCopy.ready,
      detail: count,
      roomForDetail: true,
      tap: tap,
      stays: true,
      onPressed: () => unawaited(
        tap.again
            ? tryAgain(() => _notifier.retry(OutboxLane.ready))
            : _notifier.setReady(true),
      ),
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
