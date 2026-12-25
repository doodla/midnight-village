import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design_system/copy/copy.dart';
import '../../../design_system/primitives/clock_banner.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../game/domain/game_me.dart' show GameMe, GamePhase;
import '../../game/domain/screen_table.dart' show AppScreen;
import '../../game/presentation/live_game.dart';
import '../../game/presentation/stage_seconds.dart';
import '../../game/presentation/table_screen.dart' show tableScreenProvider;
import '../domain/where_am_i.dart';
import 'home_numbers.dart';
import 'lobby_notifier.dart';
import 'show_code_page.dart';
import 'where_am_i_provider.dart';

/// The table this phone sits at and the stage it is in, the same on every
/// phone at it: which game, and the server's place in it. Nothing in it is
/// this player's own (a card, a turn, a tap, a step only this phone took).
@immutable
class TableStage {
  const TableStage({required this.code, this.gameId, this.place});

  final String code;

  /// Null while the table waits for its next game.
  final String? gameId;

  /// Null while the table waits, and until the game's first `/me/` is here.
  final int? place;

  /// Whether the table has gone on from here to [next]. A place not known yet
  /// is no other one.
  bool movedTo(TableStage next) =>
      next.gameId != gameId ||
      (place != null && next.place != null && next.place != place);

  @override
  bool operator ==(Object other) =>
      other is TableStage &&
      other.code == code &&
      other.gameId == gameId &&
      other.place == place;

  @override
  int get hashCode => Object.hash(code, gameId, place);
}

/// Null: at no table, or the table is gone, or this player is off it (02
/// stays up then, and says so). It asks the server for nothing: it watches
/// what the screen of the same moment watches.
final tableStageProvider = Provider.autoDispose<TableStage?>((ref) {
  final table = ref.watch(myTableProvider).value;
  final screen = ref.watch(
    tableScreenProvider.select((at) => at.value?.screen),
  );
  if (table == null || screen == null || screen == AppScreen.join) return null;
  final code = table.lobbyCode;
  final gameId = table.gameId;
  if (table.status == TableStatus.waiting || gameId == null) {
    if (screen == AppScreen.table || screen == AppScreen.deck) {
      final viewer = switch (ref.watch(authProvider)) {
        AuthAuthenticated(:final user) => user.id,
        _ => null,
      };
      final off = ref.watch(
        lobbyProvider(code).select(
          (lobby) => switch (lobby.value) {
            final lobby? =>
              lobby.tableClosed || lobby.players.every((p) => p.id != viewer),
            null => false,
          },
        ),
      );
      if (off) return null;
    }
    return TableStage(code: code);
  }
  return TableStage(
    code: code,
    gameId: gameId,
    place: ref.watch(
      liveGameProvider(gameId).select((game) => game.value?.server.place),
    ),
  );
});

/// The clock on the page, read from the server's stage and never from the
/// screen under it: the page is held out to somebody else, and the night
/// board's title and its clock past a turn say what this player is. So the
/// night has one title, and every phone at the table the same clock.
typedef _StageClock = ({String title, DateTime? deadline, DateTime? startedAt});

/// Null: the server's stage is not known yet, or its screen has no clock.
_StageClock? _clockOf(GameMe? me) => switch (me) {
  null || GameMe(phase: GamePhase.results) => null,
  GameMe(:final phase, :final deadline, :final stageStartedAt) => (
    title: switch (phase) {
      GamePhase.discussion => TalkCopy.headline,
      GamePhase.voting => VoteCopy.headline,
      _ => me.inLook ? CardCopy.headline : CommonCopy.nightTitle,
    },
    deadline: deadline,
    startedAt: stageStartedAt,
  ),
};

/// The settings' "Show the code" (`SettingsLayer.codePage`) at this phone's
/// table; null at none.
Widget? tableCodePage(WidgetRef ref, VoidCallback onClose) =>
    switch (ref.watch(tableStageProvider)) {
      final stage? => TableCodePage(opened: stage, onClose: onClose),
      null => null,
    };

/// [ShowCodePage] of the table as it was when the page was [opened]. Once the
/// table's stage is another one the slip is there until the page closes; the
/// page closes by itself when the table is no longer this phone's.
class TableCodePage extends ConsumerStatefulWidget {
  const TableCodePage({super.key, required this.opened, required this.onClose});

  final TableStage opened;
  final VoidCallback onClose;

  @override
  ConsumerState<TableCodePage> createState() => _TableCodePageState();
}

class _TableCodePageState extends ConsumerState<TableCodePage> {
  late var _at = widget.opened;
  var _movedOn = false;

  void _hear(TableStage? next) {
    if (next == null || next.code != _at.code) return widget.onClose();
    if (_at.movedTo(next)) setState(() => _movedOn = true);
    if (next.gameId != _at.gameId || next.place != null) _at = next;
  }

  ClockBanner? _clock() {
    final gameId = _at.gameId;
    if (gameId == null) return null;
    final game = liveGameProvider(gameId);
    final clock = ref.watch(game.select((at) => _clockOf(at.value?.server)));
    if (clock == null) return null;
    return ClockBanner(
      title: clock.title,
      countdown: stageCountdown(
        ref.read(game.notifier),
        deadline: clock.deadline,
        startedAt: clock.startedAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tableStageProvider, (_, next) => _hear(next));
    final code = widget.opened.code;
    final origin = ref.watch(appOriginProvider);
    return ShowCodePage(
      code: code,
      link: origin == null ? null : joinLink(origin, code),
      movingOn: _movedOn,
      clock: _clock(),
      onClose: widget.onClose,
    );
  }
}
