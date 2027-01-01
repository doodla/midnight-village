import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/router/back_policy.dart';
import '../../../core/requests/player_request.dart';
import '../../../design_system/feel/glide.dart';
import '../../../design_system/layout/set_words.dart';
import '../../../design_system/primitives/retained_art.dart';
import '../../../design_system/primitives/waiting_sign.dart';
import '../../../design_system/primitives/pending.dart';
import '../../../design_system/copy/copy.dart';
import '../../../design_system/feel/control_taps.dart';
import '../../../design_system/feel/foot_guard.dart';
import '../../../design_system/feel/sounds.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/models/role.dart';
import '../../../design_system/primitives/chips.dart';
import '../../../design_system/primitives/fanned.dart';
import '../../../design_system/primitives/fit_line.dart';
import '../../../design_system/primitives/mood.dart';
import '../../../design_system/primitives/notice.dart';
import '../../../design_system/primitives/panels.dart';
import '../../../design_system/primitives/paper_card.dart';
import '../../../design_system/primitives/player_row.dart';
import '../../../design_system/primitives/primary_button.dart';
import '../../../design_system/primitives/qr_picture.dart';
import '../../../design_system/primitives/role_card.dart';
import '../../../design_system/primitives/screen_frame.dart';
import '../../../design_system/primitives/secondary_button.dart';
import '../../../design_system/primitives/sheet_scaffold.dart';
import '../../../design_system/primitives/text_action.dart';
import '../../../design_system/skin/dress.dart';
import '../../../design_system/skin/ground.dart';
import '../../../design_system/skin/skin.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/presentation/auth_notifier.dart';
import '../../game/presentation/live_game.dart' show liveGameProvider;
import '../../game/presentation/table_screen.dart' show localStepsProvider;
import '../domain/card_offer.dart';
import '../domain/cards_gone.dart';
import '../domain/lobby_state.dart';
import 'deck_screen.dart'
    show deckChipLabel, deckFixWords, lengthText, minSeats, showRoleSheet;
import 'seats_line.dart';
import 'home_numbers.dart';
import 'lobby_notifier.dart';
import 'rename_sheet.dart';
import 'table_sendings.dart';
import 'table_sound_switch.dart';
import 'where_am_i_provider.dart';
import '../../../design_system/primitives/icon_action.dart';
import '../../../design_system/primitives/rule.dart';
import '../../../design_system/primitives/scrap_label.dart';

part 'at_table_view.dart';
part 'at_table_parts.dart';

/// 02 Table (first-time play spec, section 3): who is here, and the way to
/// get the others in.
///
/// - Everyone: "Scan to join" over the QR code of the table's link, large and
///   centred, the code under it, Share beside the words (copied, "Copied",
///   only where there is no share sheet); then everyone at the table as a
///   row each, their own outlined, a dropped phone dimmed with no words.
/// - Host: the deck as its chip with its cards face up (the server's
///   `deck_preview`) or the custom deck's cards, with "Edit" (03); "Start
///   the game", amber, by the server's verdict on dealing ([DealState]), else
///   what to do and a tap does it: the friends first ("Need 3 players", "Need
///   {n} more": shares the link), then the deck ("Add 1 card", "Remove 2 cards":
///   opens 03, and "Edit" is hidden: one way in); a refused deal says why; a
///   quiet "Leave" under the button that asks first ("Stay" / "Leave"), so one
///   stray tap never hands the table away.
/// - Guest: "{host} deals" over the same code, the rows, and a quiet "Leave"
///   at the end.
/// - Back asks first, host or guest, with the host's "Stay" / "Leave".
/// - A handover makes another phone the host: it switches layout, with no
///   words. A table the server says is gone says so, with "Go home".
///
/// Everything shown is the lobby ([lobbyProvider]: its body, its socket,
/// this phone's own changes merged over it), read until it answers ("One
/// moment" meanwhile); which screen shows is `/me/table/`'s: the deal puts
/// this phone in the game at once (the lobby's seat), a handover that is this
/// phone's reads it again (`LobbyNotifier`).
class AtTableScreen extends ConsumerStatefulWidget {
  const AtTableScreen({super.key});

  @override
  ConsumerState<AtTableScreen> createState() => _AtTableScreenState();
}

class _AtTableScreenState extends ConsumerState<AtTableScreen> {
  var _dealing = false;

  /// What each finger down landed on: the cards offered then, and whether it
  /// is the second half of the tap that used some ([FootGuard]).
  final _down = <int, ({CardOffer? offer, bool late})>{};

  /// The finger just lifted, whose tap this is; null without one (a screen
  /// reader, the keyboard). A tap does what was shown where its finger landed,
  /// never what came under it since.
  ({CardOffer? offer, bool late})? _finger;

  /// The offered cards, or "Play with 4", were just used.
  var _used = false;

  /// What "Play with 4" lifted of the app's own cards, until it is used or the
  /// table offers something else.
  CardOffer? _lifts;

  bool get _late => _finger?.late ?? false;

  /// Whether the cards offered have changed under the finger.
  bool _moved(CardOffer? now) =>
      _late || (_finger != null && _finger!.offer != now);

  /// 02's Leave: busy in the frame of the tap and until the phone is off the
  /// table (01 is named), its failure its own (`Pending`).
  final _leave = Pending();
  var _copied = false;

  /// What sends Start and Leave: it outlives this screen.
  late final TableSendings _sendings;

  @override
  void initState() {
    super.initState();
    _sendings = ref.read(tableSendingsProvider.notifier);
    _leave.addListener(_leaveChanged);
    // A Leave tapped on the end board, on its way or lost: this screen's now.
    final going = ref.read(tableSendingsProvider);
    if (going != null && going.tap == TableTap.leave) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final now = mounted ? ref.read(tableSendingsProvider) : null;
        if (now?.tap == TableTap.leave && now?.code == going.code) {
          _leaveTable(going.code, lost: now!.lost);
        }
      });
    }
  }

  void _leaveChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final sendings = _sendings;
    scheduleMicrotask(() => sendings.stop(TableTap.start));
    _dealt?.close();
    _leave.dispose();
    super.dispose();
  }

  int? get _viewer => switch (ref.read(authProvider)) {
    AuthAuthenticated(:final user) => user.id,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final table = ref.watch(myTableProvider.select((t) => t.value));
    if (table == null) {
      return _Waiting(
        offline: ref.watch(myTableProvider.select((t) => t.hasError)),
        onRetry: () => ref.invalidate(myTableProvider),
      );
    }
    final code = table.lobbyCode;
    final provider = lobbyProvider(code);
    ref.listen(provider, _follow);
    ref.listen(tableSendingsProvider, (was, now) => _goesAgain(was, now, code));
    final (lobby, failing) = ref.watch(provider.select(lobbyReading));
    final viewer = _viewer;
    if (lobby == null || viewer == null) {
      return _Waiting(
        offline: failing,
        onRetry: () => ref.invalidate(provider),
      );
    }
    final notifier = ref.read(provider.notifier);
    final origin = ref.watch(appOriginProvider);
    return Listener(
      onPointerDown: (event) {
        _used = _used && (FootGuardScope.of(context)?.asleep ?? false);
        _down[event.pointer] = (offer: lobby.cardOffer, late: _used);
      },
      onPointerUp: (event) {
        _finger = _down.remove(event.pointer);
        // A third quick tap is no more meant than the second.
        if (_finger?.late ?? false) _usedUp();
        // After the tap it ends.
        scheduleMicrotask(() => _finger = null);
      },
      onPointerCancel: (event) => _down.remove(event.pointer),
      child: AtTableView(
        lobby: lobby,
        viewerId: viewer,
        link: origin == null ? null : joinLink(origin, code),
        dealing: _dealing,
        still: () => _late,
        lifts: _lifts != null && _lifts == lobby.cardOffer ? _lifts : null,
        leaving: _leave.busy,
        notSent: lobby.notSent,
        leaveFailure: _leave.failure,
        copied: _copied,
        onRetry: () {
          if (_leave.failed) {
            unawaited(_leave.retry());
          } else {
            unawaited(notifier.retry());
          }
        },
        onShare: (link) => unawaited(_share(link)),
        onEditDeck: () => ref.read(localStepsProvider.notifier).openDeck(table),
        onPlayWith: (players) {
          final offer = lobby.cardOffer;
          if (_moved(offer)) return;
          _usedUp();
          if (lobby.table.autoDeck && offer?.seats == players) {
            return setState(() => _lifts = offer);
          }
          unawaited(notifier.setSeats(players));
          // A deck of the host's own was built for more: the cards to take out
          // lift, as at an open table, or 03 where the server names none.
          if (!lobby.table.autoDeck && offer?.seats != players) {
            ref.read(localStepsProvider.notifier).openDeck(table);
          }
        },
        onUseOffer: (offer) {
          if (!_moved(offer)) _useOffer(notifier, offer);
        },
        onDeal: () {
          if (!_moved(lobby.cardOffer)) unawaited(_deal(notifier));
        },
        onLeave: () => _leaveTable(code),
        onGoHome: () => ref.invalidate(myTableProvider),
        onRename: (context) => unawaited(showRenameSheet(context, code: code)),
      ),
    );
  }

  /// A tap that was lost is being sent again by itself (the line is back):
  /// its control is busy again, as if "Try again" was pressed. A Leave the
  /// player took back by staying: its line goes, and Leave is free.
  void _goesAgain(TableSending? was, TableSending? now, String code) {
    if (_sendings.staying) return _leave.abandon();
    if (now == null || now.lost || now.code != code || was?.lost != true) {
      return;
    }
    if (now.tap == TableTap.leave) {
      _leaveTable(code);
    } else if (now.tap == TableTap.start && !_dealing) {
      unawaited(_deal(ref.read(lobbyProvider(code).notifier)));
    }
  }

  /// What the lobby's changes mean beyond what it shows. A deal names its game
  /// (the deal's answer, or `game_started`) and has already put this phone in it
  /// (`LobbyNotifier`: the seat, no read): that game's `/me/` is read from
  /// the same moment, and the game's screen finds it on its way.
  void _follow(AsyncValue<LobbyState>? before, AsyncValue<LobbyState> now) {
    final lobby = now.value;
    if (lobby == null) return;
    final was = before?.value;
    if (lobby.cardOffer != _lifts) _lifts = null;
    final started = lobby.startedGameId;
    final moved = started != null && started != was?.startedGameId;
    if (moved) {
      _dealt?.close();
      _dealt = ref.listenManual(liveGameProvider(started), (_, _) {});
    }
  }

  /// The dealt game, read from the moment it is named until this screen
  /// gives way to it.
  ProviderSubscription<Object?>? _dealt;

  Future<void> _share(Uri link) async {
    setState(() => _copied = false);
    final copied = await ref.read(shareLinkProvider)(link);
    if (mounted) setState(() => _copied = copied);
  }

  Future<void> _deal(LobbyNotifier notifier) async {
    setState(() {
      _dealing = true;
      _copied = false;
    });
    await notifier.deal();
    if (mounted) setState(() => _dealing = false);
  }

  /// What was under the finger is another thing at once ("Start the game", a
  /// card, "Edit"): the second half of a double tap does nothing.
  void _usedUp() {
    FootGuardScope.of(context)
      ?..lifted()
      ..arrive(byHand: true);
    // The guard counts from the next frame; a still table draws none by itself.
    WidgetsBinding.instance.scheduleFrame();
    _used = true;
  }

  void _useOffer(LobbyNotifier notifier, CardOffer offer) {
    _usedUp();
    unawaited(notifier.useOffer(offer));
  }

  void _leaveTable(String code, {bool lost = false}) {
    // A question answered after the table gave way (the sheet closes with
    // its screen, but never leave from a screen that is gone).
    if (!mounted || _leave.busy) return;
    setState(() => _copied = false);
    final container = ProviderScope.containerOf(context, listen: false);
    final lobby = ref.read(lobbyProvider(code).notifier);
    // Off the table: `/me/table/` says where to go (01 Join). Busy until it
    // does; a read that fails frees the button and the lantern goes out.
    Future<bool> settle(bool again) {
      container.invalidate(myTableProvider);
      return readAnsweredIn(container, myTableProvider);
    }

    if (lost) return _leave.lost(lobby.leave, settle: settle);
    unawaited(_leave.run(lobby.leave, settle: settle));
  }
}

/// Before the table is known: 02's own frame (its ground and the lantern's
/// light over the village, as [AtTableView] lays it), never a bare ground;
/// its lantern out while it cannot be read (read again until it answers).
class _Waiting extends StatelessWidget {
  const _Waiting({this.offline = false, this.onRetry});

  final bool offline;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => DressScope(
    dress: AtTableView.defaultDress,
    child: ScreenFrame(
      ground: GroundKind.night,
      mood: MoodKind.lantern,
      moodLight: MoodLight.high,
      body: Align(
        alignment: Alignment.topCenter,
        child: Waiting(failing: offline, onRetry: onRetry, centred: true),
      ),
    ),
  );
}
