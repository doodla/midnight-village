import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/router/back_policy.dart';
import '../../../core/wakelock/wakelock_service.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/fit_line.dart';
import '../../../design_system/primitives/mood.dart';
import '../../../design_system/primitives/notice.dart';
import '../../../design_system/primitives/paper_piece.dart';
import '../../../design_system/primitives/paper_scrap.dart';
import '../../../design_system/primitives/primary_button.dart';
import '../../../design_system/primitives/screen_frame.dart';
import '../../../design_system/primitives/secondary_button.dart';
import '../../../design_system/primitives/text_action.dart';
import '../../../design_system/skin/art_set.dart';
import '../../../design_system/skin/dress_style.dart';
import '../../../design_system/skin/ground.dart';
import '../../../design_system/skin/skin.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import 'door_watch.dart';
import 'join_flow.dart';
import 'join_screen.dart';
import 'where_am_i_provider.dart';

/// 01, for a friend who came while the table ([code]) plays: 01's own
/// picture, standing where it stood, with their name at the feet of the one
/// before the door. They are seated by themselves when the next game is
/// got ready ([DoorWatch]); the screen stays on meanwhile, as at a table.
class DoorScreen extends ConsumerStatefulWidget {
  const DoorScreen({super.key, required this.code});

  final String code;

  @override
  ConsumerState<DoorScreen> createState() => _DoorScreenState();
}

class _DoorScreenState extends ConsumerState<DoorScreen>
    with WidgetsBindingObserver {
  late final WakelockService _wakelock = ref.read(wakelockServiceProvider);

  @override
  void initState() {
    super.initState();
    _keepAwake(_wakelock.enable(this));
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keepAwake(_wakelock.disable(this));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The platform drops the lock in the background.
    if (state == AppLifecycleState.resumed) _keepAwake(_wakelock.enable(this));
  }

  void _keepAwake(Future<void> call) => unawaited(
    call.catchError((Object e) => logger.d('Wakelock call failed: $e')),
  );

  void _home() {
    if (GoRouterState.of(context).uri.path != '/') context.go('/');
  }

  void _leave() {
    ref.read(joinFlowProvider.notifier).leaveDoor();
    _home();
  }

  @override
  Widget build(BuildContext context) {
    final watch = doorWatchProvider(widget.code);
    ref.listen(watch, (_, asking) {
      _keepAwake(
        asking == DoorAsking.stopped
            ? _wakelock.disable(this)
            : _wakelock.enable(this),
      );
    });
    // Seated: a table's link has done its work (as 01's own join).
    ref.listen(myTableProvider, (_, table) {
      if (table.value != null) _home();
    });
    final auth = ref.watch(authProvider);
    return BackHandler(
      onBack: _leave,
      child: DoorView(
        name: auth is AuthAuthenticated ? auth.user.displayName : '',
        asking: ref.watch(watch),
        onAgain: ref.read(watch.notifier).again,
        onLeave: _leave,
      ),
    );
  }
}

/// [DoorScreen] drawn from plain values.
class DoorView extends StatelessWidget {
  DoorView({
    super.key,
    required this.name,
    DoorAsking asking = DoorAsking.on,
    required VoidCallback onAgain,
    required this.onLeave,
  }) : line = JoinCopy.nextGame,
       under = switch (asking) {
         DoorAsking.on => null,
         // Lost, the table is asked on by itself: the screen's lantern says
         // it.
         DoorAsking.lost => const LostSign(spoken: BannerCopy.offline),
         DoorAsking.stopped => Semantics(
           container: true,
           liveRegion: true,
           child: SecondaryButton(
             label: BannerCopy.tryAgain,
             size: ButtonSize.compact,
             onPressed: onAgain,
           ),
         ),
       };

  /// Their seat was freed: one tap sits them down again.
  DoorView.freed({
    super.key,
    required this.name,
    bool sitting = false,
    bool notSent = false,
    required VoidCallback onSit,
    required this.onLeave,
  }) : line = JoinCopy.seatEmpty,
       under = SecondaryButton(
         label: notSent ? BannerCopy.tryAgain : JoinCopy.sitAgain,
         size: ButtonSize.compact,
         busy: sitting,
         onPressed: onSit,
       );

  final String name;
  final Words line;

  /// Under the line; its room is always there, so nothing moves when it
  /// comes.
  final Widget? under;
  final VoidCallback onLeave;

  /// The picture comes down to the line and Leave, clear of them at the
  /// phone's text size (large, the line takes two rows).
  static double _wordsRoom(BuildContext context) =>
      _leaveRoom + MediaQuery.textScalerOf(context).scale(_lineRoom);
  static const _leaveRoom = 100.0;
  static const _lineRoom = 68.0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final type = skin.typography;
    return ScreenFrame(
      dress: JoinView.defaultDress,
      ground: GroundKind.night,
      mood: MoodKind.lantern,
      topArt: skin.art.streetDoor,
      topArtLayout: TopArtLayout.fill,
      onArt: (
        Scene.doorstep,
        PaperPiece(
          part: PaperPart.tag,
          id: name,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.smPlus,
              vertical: Space.xs,
            ),
            child: FitWords(
              name,
              textAlign: TextAlign.center,
              style: type.name.copyWith(
                color: skin.ground(GroundKind.paper).text,
              ),
            ),
          ),
        ),
      ),
      artFoot: _wordsRoom(context),
      body: Builder(
        builder: (context) => Column(
          mainAxisSize: MainAxisSize.min,
          spacing: Space.sm,
          children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: FitWords(
                line,
                noWidow: true,
                textAlign: TextAlign.center,
                style: type.headline.copyWith(color: context.ground.text),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: PaperScrap.touchHeight,
              ),
              child: under,
            ),
          ],
        ),
      ),
      actions: [TextAction(label: CommonCopy.leave, onPressed: onLeave)],
    );
  }
}
