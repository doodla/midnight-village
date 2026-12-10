import 'dart:async';
import 'dart:math' as math;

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
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/progress_pips.dart';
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
import 'pending_names.dart';
import 'tags_by_button.dart';

/// 04 Your card (first-time play spec, section 3, the look stage): the dealt
/// card face down, as large as the screen allows; holding it shows the role
/// text ([GameMe.report]'s card) for as long as it is held; "Ready" is
/// locked until the card has been turned on this phone in this stage (a
/// tap on it replays the hold cue), then sends `ready` through the game's
/// outbox and shows "Ready ✓". Beside and over the button, every player's
/// name tag ([TagsByButton]), yours first: lifted, named, for each still to
/// look, a green seal for each one ready. Their room is kept from the start,
/// so the card is one size all through the stage. Where the server did not
/// say who is pending, plain pips under the button count instead. The time
/// left (the table's `card_look_seconds`, by the server's deadline) is on the
/// clock banner in every state; a `/me/` with no deadline draws no number
/// (the server has none: a table set to 0 has no look stage).
///
/// While held, the card turns over where it is (a friendly game: no popup,
/// no moving it out from under the thumb).
///
/// A phone that restarts in the look stage reads its own `ready` from `/me/`:
/// ready, it opens at "Ready ✓". Not yet, but it had seen its card: this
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

  /// The game as the shell has it (`/me/` with this phone's taps on it).
  final LiveGame game;
  final String gameId;

  @override
  ConsumerState<YourCardScreen> createState() => _YourCardScreenState();
}

class _YourCardScreenState extends ConsumerState<YourCardScreen> {
  final _replay = CueReplay();

  /// The stage in which this phone held its card for a reveal that counts.
  String? _revealedIn;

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
    final progress = me.progress;
    final unsent = widget.game.unsent.contains(OutboxLane.ready);
    final tagged = PendingNames.shows(me);
    return ScreenFrame(
      ground: GroundKind.night,
      topScene: LayeredSceneId.nightVillage,
      topArtLayout: TopArtLayout.backdrop,
      fitsHeight: true,
      topSlot: ClockBanner(
        title: CardCopy.headline,
        countdown: stageCountdown(
          _notifier,
          deadline: me.deadline,
          startedAt: me.stageStartedAt,
        ),
      ),
      body: LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: TagsByButton.underCard,
          children: [
            Expanded(
              child: LayoutBuilder(
                // The card takes the whole room between the title and the
                // foot (the face's portrait is as large as that allows); it
                // is the screen's board, which stands first at the nightfall.
                builder: (context, room) => Center(
                  child: ChangePart(
                    name: ScreenPart.board,
                    child: _card(
                      me,
                      math.min(room.maxWidth, HeldFace.maxWidth),
                      room.maxHeight,
                    ),
                  ),
                ),
              ),
            ),
            if (tagged)
              ChangePart(
                name: ScreenPart.foot,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TagsByButton.underCard,
                  children: [
                    if (unsent) _notSent(),
                    _foot(context, me, box.maxHeight),
                  ],
                ),
              ),
          ],
        ),
      ),
      actionGap: Space.lg,
      actions: [
        if (!tagged && unsent) _notSent(),
        if (!tagged) _button(me),
        if (progress != null && !tagged)
          ProgressPips(
            done: progress.done,
            total: progress.needed,
            label: CommonCopy.progress.fill({
              'd': progress.done,
              'n': progress.needed,
            }),
            centred: true,
          ),
      ],
    );
  }

  /// Every label [_button] says, for the room beside it.
  static const _labels = [
    CardCopy.ready,
    CardCopy.readyLocked,
    CommonCopy.readyDone,
  ];

  Widget _notSent() => Notice(
    message: BannerCopy.notSent,
    action: BannerCopy.tryAgain,
    onAction: () => unawaited(_notifier.retry(OutboxLane.ready)),
  );

  /// The tags and the button on one footing ([TagsByButton]), at the one
  /// size a [body] this tall holds with every name drawn
  /// ([PendingNames.sizeIn]).
  Widget _foot(BuildContext context, GameMe me, double body) => TagsByButton(
    me,
    gone: PendingNames.goneOf(me, widget.game.presence),
    labels: _labels,
    size: PendingNames.sizeIn(
      body,
      (size) =>
          TagsByButton.leastLook(context, me, size: size, labels: _labels),
    ),
    button: _button(me),
  );

  /// The card the night board's "You" is carried from (`CardFlight`), face
  /// down whatever is up as it goes.
  Widget _card(GameMe me, double width, double height) => CardFlightFrom(
    tag: CardFlightTag.own,
    child: TeachingHold(
      target: CardCopy.headline,
      face: me.report.card,
      replay: _replay,
      inPlace: true,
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
    if (me.ready ?? false) {
      return const PrimaryButton.done(
        label: CommonCopy.readyDone,
        size: ButtonSize.large,
      );
    }
    if (_revealedIn != me.stage) {
      return PrimaryButton.locked(
        label: CardCopy.readyLocked,
        onLockedTap: _replay.replay,
        size: ButtonSize.large,
      );
    }
    return PrimaryButton(
      label: CardCopy.ready,
      onPressed: () => unawaited(_notifier.setReady(true)),
      size: ButtonSize.large,
    );
  }
}
