import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/layout/set_words.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/faces/face_content.dart';
import '../../../../design_system/faces/held_face.dart';
import '../../../../design_system/faces/night_report.dart';
import '../../../../design_system/night/night_pick.dart';
import '../../../../design_system/primitives/face_down_card.dart';
import '../../../../design_system/primitives/kept_part.dart';
import '../../../../design_system/primitives/paper_flip.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sent_tap.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/skin/dress.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/skin_choice.dart';
import '../../../../design_system/teach/teach_once.dart';
import '../../../../design_system/teach/teaching_hold.dart';
import '../../domain/game_me.dart';
import '../live_game.dart';
import '../stage_seconds.dart';
import 'card_frame.dart';
import 'lane_tap.dart';
import 'own_stage.dart';
import 'waiting_tags.dart';

/// 04 Your card (first-time play spec, section 3, the look stage): the dealt
/// card face down, as large as the screen allows; holding it shows the role
/// text ([GameMe.report]'s card) for as long as it is held; "Ready" is locked
/// until the card has been turned on this phone in this stage (a tap on it
/// replays the hold cue), then sends `ready` through the game's outbox: it
/// stays down until the server has it (lost, it says "Try again"), and rests
/// as a check and how many are ready. Until then the count is under the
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
  });

  /// How the screen is dressed (`ScreenFrame.dress`; null: as the screen
  /// above it).
  final Dress? dress;

  /// Where this device keeps the look stage its card was seen in
  /// (`DevicePreferences`, beside the learned cues).
  static const lookedPrefix = 'mv.looked.v1.';

  /// The game as the shell had it when it built the screen, which then hears it
  /// itself ([OwnStage]).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<YourCardScreen> createState() => _YourCardScreenState();
}

class _YourCardScreenState extends ConsumerState<YourCardScreen>
    with OwnStage, SentTap, LaneTap {
  final _replay = CueReplay();
  final _tags = TagPlanner();

  @override
  String get gameId => widget.gameId;

  @override
  LiveGame handedBy(YourCardScreen widget) => widget.game;

  @override
  bool inStage(GameMe me) => me.inLook;

  /// `/me/` with this phone's ready only once the server has it.
  late GameMe _me;
  var _tap = ButtonTap.rest;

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
  Widget build(BuildContext context) {
    final (me, ready) = shown(
      (game) => (game!.settledMe, LaneTap.of(game, OutboxLane.ready)),
    );
    _me = me;
    _tap = laneTap(ready);
    return DressScope(
      dress: widget.dress ?? Dress.paper,
      child: PageOf(page: this, child: _page),
    );
  }

  late final Widget _page = PartOf(
    read: (_YourCardScreenState page) => (
      countdown: stageCountdown(
        page._notifier,
        deadline: page._me.deadline,
        startedAt: page._me.stageStartedAt,
      ),
      report: page._me.report,
      seats: page._me.seats,
      tags: WaitingTags.shows(page._me),
    ),
    build: _frame,
  );

  Widget _frame(BuildContext context, _Look look) => CardFrame(
    countdown: look.countdown,
    // The card takes the whole room between the title and the foot (the
    // face's portrait is as large as that allows); it is the screen's
    // board, which stands first at the nightfall.
    board: (context, room) => _card(
      look.report.card,
      math.min(room.maxWidth, HeldFace.maxWidth),
      room.maxHeight,
      _reach(context, look, room),
    ),
    actions: [
      PartOf(
        read: (_YourCardScreenState page) => page._held,
        build: look.tags ? _footWithTags : _foot,
      ),
    ],
  );

  Widget _footWithTags(BuildContext context, bool held) =>
      _foot(context, held, tags: true);

  /// The button and the tags, out of sight and out of a finger's reach while
  /// the card is held. A screen reader keeps them and can press them: its card
  /// stays up until it is put down, and in a browser nothing says it moved on.
  Widget _foot(BuildContext context, bool held, {bool tags = false}) =>
      _OutOfReach(
        when: held,
        child: AnimatedOpacity(
          opacity: held ? 0 : 1,
          duration: Motion.within(
            context,
            held ? PaperFlip.turn : PaperFlip.turnBack,
          ),
          alwaysIncludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _actionGap,
            children: [_readyPart, if (tags) _tagsPart],
          ),
        ),
      );

  late final Widget _readyPart = PartOf(
    read: (_YourCardScreenState page) => (
      ready: page._me.ready ?? false,
      looked: page._revealedIn == page._me.stage,
      count: switch (page._me.progress) {
        final progress? => CommonCopy.progress.fill({
          'd': progress.done,
          'n': progress.needed,
        }),
        null => null,
      },
      tap: page._tap,
    ),
    build: _button,
  );

  late final Widget _tagsPart = PartOf(
    read: (_YourCardScreenState page) => page._me,
    build: (context, me) => WaitingTags(me, planner: _tags),
  );

  static const _actionGap = Space.xs;

  /// How far the held card comes down: to the button, and into its room (its
  /// two lines), the tags' and the margin under them where the room above is
  /// too low to read a role in; as clear of the screen's edge as a face over
  /// the night board.
  double _reach(BuildContext context, _Look look, BoxConstraints room) {
    const toButton = ScreenFrame.overActions;
    final lacks = HeldFace.readable(context) - room.maxHeight;
    if (lacks <= toButton || !look.tags) return toButton;
    final tags = WaitingTags.heightOf(
      context,
      look.seats,
      _tags,
      room.maxWidth,
    );
    final type = context.skin.typography;
    final button = [
      for (final style in [type.buttonLabelLarge, type.caption])
        SetWords.of(context, CardCopy.ready, style).lineHeight,
    ].fold(0.0, (sum, line) => sum + line);
    const margin = Space.screenBottom - Space.sm;
    return math.min(
      lacks,
      toButton +
          math.max(ButtonSize.large.primaryHeight, button) +
          _actionGap +
          tags +
          margin,
    );
  }

  /// The card the night board's "You" is carried from (`CardFlight`), face
  /// down whatever is up as it goes.
  Widget _card(FaceContent face, double width, double height, double reach) =>
      CardFlightFrom(
        tag: CardFlightTag.own,
        child: TeachingHold(
          target: CardCopy.headline,
          face: face,
          replay: _replay,
          inPlace: true,
          reach: reach,
          onRevealChanged: (shown) {
            if (mounted) setState(() => _held = shown);
          },
          onRevealed: () {
            if (_revealedIn != _me.stage) unawaited(_remember(_me));
            if (mounted) setState(() => _revealedIn = _me.stage);
          },
          cover: (teaching) => FaceDownCard(
            size: FaceDownSize.hero,
            cardWidth: width,
            cardHeight: height,
            hold: teaching,
          ),
        ),
      );

  Widget _button(BuildContext context, _Ready shows) {
    if (shows.ready) {
      return PrimaryButton.done(
        label: shows.count ?? CommonCopy.readyDone,
        roomForDetail: true,
        size: ButtonSize.large,
      );
    }
    if (!shows.looked) {
      return PrimaryButton.locked(
        label: CardCopy.readyLocked,
        detail: shows.count,
        roomForDetail: true,
        onLockedTap: _replay.replay,
        size: ButtonSize.large,
      );
    }
    return PrimaryButton(
      label: CardCopy.ready,
      detail: shows.count,
      roomForDetail: true,
      tap: shows.tap,
      onPressed: _press,
      size: ButtonSize.large,
    );
  }

  void _press() => unawaited(
    _tap.again
        ? tryAgain(() => _notifier.retry(OutboxLane.ready))
        : _notifier.setReady(true),
  );
}

/// What 04's frame and card show.
typedef _Look = ({
  Countdown? countdown,
  NightReport report,
  List<NightSeat> seats,
  bool tags,
});

/// What its button shows.
typedef _Ready = ({bool ready, bool looked, Words? count, ButtonTap tap});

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
