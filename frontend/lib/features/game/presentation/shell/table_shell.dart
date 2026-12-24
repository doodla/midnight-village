import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/logging/app_logger.dart';
import '../../../../core/wakelock/wakelock_service.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_board.dart' show BoardKeep;
import '../../../../design_system/primitives/art_precache.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/scene_switcher.dart';
import '../../../../design_system/primitives/layered_art.dart' show SceneLead;
import '../../../../design_system/primitives/sky_stage.dart';
import '../../../../design_system/skin/card_back.dart';
import '../../../../design_system/skin/card_back_scope.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../../../design_system/village/friend_house.dart' show HouseLight;
import '../../../../design_system/village/village_scope.dart';
import '../../../lobby/presentation/at_table_screen.dart';
import '../../../lobby/presentation/deal_heard.dart';
import '../../../lobby/presentation/deck_screen.dart';
import '../../../lobby/presentation/join_screen.dart';
import '../../../lobby/domain/lobby_state.dart';
import '../../../lobby/presentation/lobby_notifier.dart';
import '../../../lobby/presentation/where_am_i_provider.dart';
import '../../domain/game_me.dart' show GameMe, GamePhase;
import '../../domain/screen_table.dart';
import '../../domain/stage_progress.dart' show ProgressStage;
import '../card_back_provider.dart';
import '../live_game.dart';
import '../table_screen.dart';
import 'art_ahead.dart';
import 'end_screen.dart';
import 'night_screen.dart';
import 'table_changes.dart';
import 'talk_screen.dart';
import 'vote_screen.dart';
import 'waits.dart';
import 'your_card_screen.dart';

/// The app's one place for a table: it shows exactly the screen
/// [tableScreenProvider] names ([screenFor] on `/me/table/`, the
/// table's game's `/me/` and the local steps) and nothing else decides
/// which. No socket event, timer or tap navigates: they change what the
/// server is fetched to say, and the screen follows.
///
/// - 01 Join, 02 Table, 03 Deck (`features/lobby`), 04 Your card, the
///   night board (06, 05 while `/me/` loads), 08 Talk, 09 Vote and the end
///   board (its calm wait while the results load; its reveal once per result,
///   for a phone that saw the game played: [EndRevealLatch]). While a
///   game screen's `/me/` loads it shows that screen's own frame with the
///   one waiting body in it (`waits.dart`, [Waiting]): never a bare ground.
/// - A change of screen is played as [TableChanges] declares it: a quick
///   fade ([Motion.settle]) unless declared otherwise; four changes the
///   whole table shares, each over the sky's stage (`SkyStage`): the deal to
///   the card (nightfall, [Motion.nightfall]), the night to the talk (dawn,
///   [Motion.dawn]), the talk to the vote (the sun steps on,
///   [Motion.voteOpens]) and the vote to the end board (dusk,
///   [Motion.voteEnds]): the leaving screen folds away over the stage and
///   the arriving one stands up (at the nightfall and the dawn, its button
///   first). 04 to the board carries the card. With reduce motion it is
///   instant. Every control of the arriving screen takes a touch from the
///   first frame (its foot: `FootGuard`): the touch settles the change
///   and is the press of what it lands on; nothing waits for any of it. A
///   screen whose `/me/` is loading is the change's destination, held: its
///   data stands up on its frame from when it comes (04, 09 and the end
///   board once the frame is up, as [TableChanges.landed] says; before
///   that, and on the others, it comes in in place).
/// - Night falls at once only for a deal this phone was there for
///   ([DealHeard]). Told of a game late, it stays where it is (the opening,
///   02, 03, the end board) until the game's `/me/` says its stage, and goes
///   straight to that screen.
/// - While nothing is known yet (the first `/me/table/`), the opening, as
///   it was while the saved account was read back (`OpeningWait`), its
///   lantern out with "Try again" when that fetch fails (it is retried until
///   it succeeds). Over a screen that is shown, the screen's own lantern,
///   out, whenever the fetches that keep it true fail (the socket down or
///   not); the seat and the screen stay.
/// - The night board stays on its turn past the turn's window (into the next
///   one, or the talk) exactly while a card is open on it, or the results its
///   Choose waits for have come and will open one ([NightBoard.onKeep]). It is
///   drawn from the turn's own view with the night's latest results; the
///   touch lets the screen the table names come, the dawn with it. Results
///   with nothing new for that turn (a pass) let it go at once.
/// - The screen is kept awake while the shell is shown.
class TableShell extends ConsumerStatefulWidget {
  const TableShell({super.key});

  @override
  ConsumerState<TableShell> createState() => _TableShellState();
}

class _TableShellState extends ConsumerState<TableShell>
    with WidgetsBindingObserver {
  late final WakelockService _wakelock;

  /// This phone was at the table (02, 03) or at the end of the game before
  /// (a deal straight after play again) and a game has started: until the
  /// night's own `/me/` lands, the night's first screen is the card's frame.
  var _dealt = false;

  /// The game whose card back has been decoded (the fallback's is decoded at
  /// start).
  String? _backWarmFor;

  /// The live night board's view, key and screen, while one is up.
  GameMe? _board;
  String? _boardKey;
  AppScreen? _boardScreen;

  /// What the board last said through [NightBoard.onKeep].
  var _boardKeeps = BoardKeep.nothing;

  void _keep(BoardKeep keeps) {
    if (mounted && keeps != _boardKeeps) setState(() => _boardKeeps = keeps);
  }

  /// The board's turn, kept up past it with [game]'s latest results, or
  /// null when the screen [shown] names is the one to show.
  GameMe? _kept(TableScreen shown, LiveGame? game) {
    final board = _board;
    final turn = board?.prompt;
    final me = game?.me;
    if (_boardKeeps == BoardKeep.nothing ||
        board == null ||
        turn == null ||
        me == null) {
      return null;
    }
    if (me.gameId != board.gameId || me.playerId != board.playerId) {
      return null;
    }
    // Her follow-up is a new turn of the same window: the live board's own.
    final sameWindow = me.inWindow && me.prompt?.stage == turn.stage;
    final kept = board.withNightOf(me);
    final stays =
        _boardKeeps == BoardKeep.open ||
        kept.report.opensAfter(board.report, turn);
    return switch (shown.screen) {
      AppScreen.yourCard || AppScreen.nightBoard when sameWindow => null,
      AppScreen.talk when sameWindow => kept,
      AppScreen.yourCard ||
      AppScreen.nightBoard ||
      AppScreen.talk when stays => kept,
      _ => null,
    };
  }

  void _boardShown(TableScreen shown, LiveGame? game, String key) {
    final live =
        shown.gameId != null &&
        (shown.screen == AppScreen.yourCard ||
            shown.screen == AppScreen.nightBoard) &&
        _boardOpen(game);
    if (!live) {
      _board = null;
      _boardKey = null;
      _boardKeeps = BoardKeep.nothing;
      return;
    }
    if (_boardKey != key) _boardKeeps = BoardKeep.nothing;
    _board = game!.me;
    _boardKey = key;
    _boardScreen = shown.screen;
  }

  @override
  void initState() {
    super.initState();
    _wakelock = ref.read(wakelockServiceProvider);
    _keepAwake(_wakelock.enable(this));
    WidgetsBinding.instance.addObserver(this);
    _warmVillage();
  }

  /// What the nightfall draws, decoded before it, at the size it draws it,
  /// so it never plays over an empty sky and the same decoded pictures are
  /// found: its stage ([SkyStage.art]) and 04's village. Not awaited: the
  /// app does not start slower for it. When the shell first shows, since the
  /// deal comes to every phone (the table has no game to decode ahead for).
  void _warmVillage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      SceneSwitcher.precacheHeader(context);
      unawaited(
        precacheArt(
          SkyStage.art(context.skin),
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          bundle: DefaultAssetBundle.of(context),
        ),
      );
    });
  }

  /// The back this game draws, decoded once, when the game is first named:
  /// only the back in use (`gameCardBackProvider`).
  void _warmBack(String gameId) {
    if (_backWarmFor == gameId) return;
    _backWarmFor = gameId;
    final wolf = ref.read(gameWerewolfPortraitProvider(gameId));
    if (wolf != WerewolfPortrait.fallback) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(precacheWerewolf(context, wolf));
      });
    }
    final back = ref.read(gameCardBackProvider(gameId));
    if (back == CardBack.fallback) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(precacheCardBack(context, back));
    });
  }

  /// The screen whose [ArtAhead] is being decoded; a new one stops it.
  String? _aheadFor;

  /// [ArtAhead] for the screen up now, once per screen of a game, from the
  /// frame after it shows.
  void _warmAhead(TableScreen shown, LiveGame? game) {
    final me = game?.me;
    final gameId = shown.gameId;
    if (me == null || gameId == null) return;
    final key = '${shown.screen.name}|$gameId|${me.playerId}';
    if (_aheadFor == key) return;
    _aheadFor = key;
    final wolf = ref.read(gameWerewolfPortraitProvider(gameId));
    final uses = ArtAhead.of(shown.screen, me, context.skin, wolf);
    if (uses.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        precacheArt(
          uses,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          bundle: DefaultAssetBundle.of(context),
          paced: true,
          stop: () => !mounted || _aheadFor != key,
        ),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _keepAwake(_wakelock.disable(this));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The platform drops the lock in the background. (The game fetches
    // again on resume by itself: `appResumesProvider`.)
    if (state == AppLifecycleState.resumed) _keepAwake(_wakelock.enable(this));
  }

  void _keepAwake(Future<void> call) => unawaited(
    call.catchError((Object e) => logger.d('Wakelock call failed: $e')),
  );

  @override
  Widget build(BuildContext context) {
    final shown = _arrived(ref.watch(tableScreenProvider).value);
    switch (shown?.screen) {
      case AppScreen.table || AppScreen.deck || AppScreen.end:
        _dealt = true;
      case AppScreen.yourCard || AppScreen.nightBoard:
        break;
      case _:
        _dealt = false;
    }
    final tableFailing = ref.watch(
      myTableProvider.select((table) => table.hasError),
    );
    final gameId = shown?.gameId;
    if (gameId != null) _warmBack(gameId);
    // A phone at the game's night, talk or vote is in it when the results
    // come: its end board plays the reveal.
    if (gameId != null &&
        switch (shown?.screen) {
          AppScreen.yourCard ||
          AppScreen.nightBoard ||
          AppScreen.talk ||
          AppScreen.vote => true,
          _ => false,
        }) {
      ref.read(endRevealLatchProvider).inPlay(gameId);
    }
    final gameAsync = gameId == null
        ? null
        : ref.watch(liveGameProvider(gameId));
    final game = gameAsync?.value;
    if (shown != null) _warmAhead(shown, game);
    // The wait for a game's first `/me/`: failing is told in the wait's own
    // frame, with "Try again" to read it now.
    final failing = gameAsync?.hasError ?? false;
    void readNow() {
      if (gameId != null) {
        unawaited(ref.read(liveGameProvider(gameId).notifier).refresh());
      }
    }

    final kept = shown == null ? null : _kept(shown, game);
    final (key, screen, held) = switch (shown) {
      _? when kept != null => (
        _boardKey!,
        NightScreen(gameId: gameId!, game: game, kept: kept, onKeep: _keep),
        false,
      ),
      // Nothing known yet (the first `/me/table/`): the opening, as it was
      // while the saved account was read back, so the app opens in one
      // place until it knows where the player is.
      null => (
        'opening',
        OpeningWait(
          // `tableScreen` turns a read that is being retried into a plain
          // loading: the read itself says whether it is failing.
          unanswered: tableFailing,
          onRetry: () => ref.invalidate(myTableProvider),
        ),
        false,
      ),
      _ => _screen(shown, game, failing: failing, onRetry: readNow),
    };
    if (shown != null && kept == null) _boardShown(shown, game, key);
    final stage = (
      key: key,
      screen: kept != null ? _boardScreen : shown?.screen,
    );
    // Offline: a screen is shown and the fetches that keep it true fail (a
    // socket refused while fetches work changes nothing on the screen, and
    // a fetch that fails with the socket up is no less a phone the server
    // cannot reach). The waits above say it in their own frame.
    final offline =
        shown != null && ((game?.fetchFailing ?? false) || tableFailing);
    // A night well on as this phone comes back to it does not fall again.
    PhaseChange changeBetween(_Stage from, _Stage to) =>
        to.screen == AppScreen.nightBoard &&
            _fromTable(from.screen) &&
            _missedDeal(gameId)
        ? PhaseChange.crossfade
        : TableChanges.between(from.screen, to.screen, held: held);
    return Stack(
      children: [
        Positioned.fill(
          child: CardFlight<_Stage>(
            stage: stage,
            changeBetween: changeBetween,
            child: VillageScope(
              homes: _homesNow(shown, game),
              child: SkyHomeScope(
                home: _home,
                child: SceneLead(
                  layer: SkyStage.moonLayer,
                  child: SceneSwitcher<_Stage>(
                    stage: stage,
                    held: held,
                    landed: (played, to) =>
                        TableChanges.landed(played, to.screen),
                    changeBetween: changeBetween,
                    byHand: (from, to) =>
                        TableChanges.byHand(from.screen, to.screen),
                    // Every card of the game, on every screen of it, has the
                    // game's one back; the screens that are not a game's (01 to
                    // 03) the fallback.
                    child: CardBackScope(
                      back: gameId == null
                          ? null
                          : ref.watch(gameCardBackProvider(gameId)),
                      child: WerewolfPortraitScope(
                        portrait: gameId == null
                            ? null
                            : ref.watch(gameWerewolfPortraitProvider(gameId)),
                        child: screen,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (offline) const _OfflineBanner(),
      ],
    );
  }

  /// Who is home, for the houses on the hill: at 02 and 03 the list they
  /// show, followed without building the shell again as it changes; from the
  /// talk on everyone but who has left ([StageProgress.gone]). Through the
  /// night the lobby's last word stays: the night says nothing of anyone.
  List<HouseLight> _homesNow(TableScreen? shown, LiveGame? game) {
    if (game != null) {
      final GameMe(:seats, :progress) = game.me;
      final day = progress != null && progress.stage != ProgressStage.look;
      if (!day && _homes.length == seats.length) return _homes;
      return _homes = [
        for (final seat in seats)
          day && progress.gone.contains(seat.id)
              ? HouseLight.out
              : HouseLight.lit,
      ];
    }
    if (shown?.screen case AppScreen.table || AppScreen.deck) {
      final code = ref.watch(myTableProvider.select((t) => t.value?.lobbyCode));
      if (code == null) return _homes;
      final lobby = lobbyProvider(code);
      ref.listen(lobby, (_, now) => _homes = _seated(now.value) ?? _homes);
      _homes = _seated(ref.read(lobby).value) ?? _homes;
    }
    return _homes;
  }

  List<HouseLight>? _seated(LobbyState? lobby) => lobby == null
      ? null
      : [
          for (var seat = 0; seat < lobby.seatedCount; seat++)
            lobby.players.elementAtOrNull(seat)?.connected ?? true
                ? HouseLight.lit
                : HouseLight.dimmed,
        ];

  var _homes = const <HouseLight>[];

  /// Where the end board draws its band, told by it as it lays out: the
  /// dusk lands there.
  final _home = SkyHome();

  /// The last player whose `/me/` came, and how many times it has changed
  /// to another: a screen waiting for its `/me/` keeps the key it will have
  /// when the `/me/` comes, so its data lands on the same screen.
  Object? _player;
  var _phone = 0;

  int _phoneOf(Object? player) {
    if (player != null && player != _player) {
      if (_player != null) _phone++;
      _player = player;
    }
    return _phone;
  }

  /// The screen shown, as the last build had it.
  TableScreen? _last;

  bool _missedDeal(String? gameId) =>
      gameId != null && !ref.read(dealHeardProvider).of(gameId);

  /// The screen to show for the one the table names: that one, but for a game
  /// it does not know the stage of ([TableScreen.stageKnown]), or a night from
  /// 02, 03 or the end board whose deal this phone missed ([DealHeard]: the
  /// look or a turn). The screen up then stays (the opening, with none yet)
  /// until the game's `/me/` says where it is, or cannot be read.
  TableScreen? _arrived(TableScreen? named) {
    final gameId = named?.gameId;
    if (gameId != null &&
        _last?.gameId != gameId &&
        (!named!.stageKnown ||
            named.screen == AppScreen.nightBoard &&
                _fromTable(_last?.screen) &&
                _missedDeal(gameId))) {
      final game = ref.watch(liveGameProvider(gameId));
      if (!game.hasValue && !game.hasError) return _last;
    }
    return _last = named;
  }

  static bool _fromTable(AppScreen? screen) => switch (screen) {
    AppScreen.table || AppScreen.deck || AppScreen.end => true,
    _ => false,
  };

  /// The screen for [shown], the key that says when it is another one, and
  /// whether it is held (its `/me/` loading: its own frame, waiting).
  (String, Widget, bool) _screen(
    TableScreen shown,
    LiveGame? game, {
    required bool failing,
    required VoidCallback onRetry,
  }) {
    final gameId = shown.gameId;
    // The player too: a `/debug` perspective switch is another phone, and
    // nothing of one player's screen (a reveal, picks) carries to the next.
    final key = '${shown.screen.name}|$gameId|${_phoneOf(game?.me.playerId)}';
    final waitKey = '$key|wait';
    // A game screen is built only from a `/me/` of its own phase: when the
    // table names a later phase than the `/me/` held (it is being fetched),
    // the screen waits on its ground with nothing on it, never showing the
    // earlier phase's values (the talk's count as the vote's).
    LiveGame? at(GamePhase phase) =>
        game != null && game.me.phase == phase ? game : null;
    final night = at(GamePhase.night);
    final talk = at(GamePhase.discussion);
    final vote = at(GamePhase.voting);
    final end = at(GamePhase.results);
    return switch (shown.screen) {
      // 01 to 03 (features/lobby) read the table and the lobby themselves.
      // The app's 01 is `HomeGate`'s own (one 01 through a busy way in);
      // this one is a shell shown on its own.
      AppScreen.join => (key, const JoinScreen(), false),
      AppScreen.table => (key, const AtTableScreen(), false),
      AppScreen.deck => (key, const DeckScreen(), false),
      AppScreen.yourCard when night != null && night.me.window == 0 => (
        key,
        YourCardScreen(game: night, gameId: gameId!),
        false,
      ),
      // 04 while its `/me/` loads: its own frame, village and headline, so
      // the card arrives onto the screen it belongs to (a scene lands on it),
      // in place. The board's: 05's key, which the night most often opens
      // on.
      AppScreen.yourCard || AppScreen.nightBoard
          when night == null &&
              gameId != null &&
              (shown.screen == AppScreen.yourCard ||
                  _dealt && !_missedDeal(gameId)) =>
        (
          shown.screen == AppScreen.yourCard ? key : waitKey,
          CardWait(failing: failing, onRetry: onRetry),
          true,
        ),
      // A game this phone missed the deal of, that cannot be read either.
      AppScreen.nightBoard
          when night == null && failing && (_dealt || !shown.stageKnown) =>
        (waitKey, GameWait(failing: failing, onRetry: onRetry), false),
      AppScreen.yourCard || AppScreen.nightBoard when gameId != null => (
        // 05 and the board fade into each other too.
        '$key|${_boardOpen(night) ? 'board' : 'wait'}',
        NightScreen(gameId: gameId, game: night, onKeep: _keep),
        night == null,
      ),
      AppScreen.talk when talk != null => (
        key,
        TalkScreen(game: talk, gameId: gameId!),
        false,
      ),
      AppScreen.vote when vote != null => (
        key,
        VoteScreen(game: vote, gameId: gameId!),
        false,
      ),
      // The results being read are one wait, however many answers (`/me/`,
      // then the results) come before them: one key, so the wait is not
      // crossfaded into itself (its sign would blink). It is the board's own
      // frame, held: the board stands up on it (`TableChanges.boardLands`).
      AppScreen.end when gameId != null => (
        end?.outcome == null ? '${shown.screen.name}|$gameId|wait' : key,
        EndScreen(gameId: gameId, game: end),
        end?.outcome == null,
      ),
      // 08 while its `/me/` loads: its own frame, the layered dawn and the
      // headline, so the day breaks on the screen it belongs to; the talk
      // comes in in place.
      AppScreen.talk => (
        key,
        TalkWait(failing: failing, onRetry: onRetry),
        true,
      ),
      // 09 while its `/me/` loads: its own frame, the band and the headline;
      // the vote stands up on it (`TableChanges.boardLands`).
      AppScreen.vote => (
        key,
        VoteWait(failing: failing, onRetry: onRetry),
        true,
      ),
      // A game screen with no game, which the screen table never names.
      _ => (key, GameWait(failing: failing, onRetry: onRetry), false),
    };
  }

  static bool _boardOpen(LiveGame? game) {
    final me = game?.me;
    return me != null && me.inWindow && me.prompt != null;
  }
}

/// Which screen the shell shows: its key (it changes with the screen, the
/// game and the player) and the screen the table names.
typedef _Stage = ({String key, AppScreen? screen});

/// This phone cannot reach the server: said by the screen's own lantern
/// going out (`LostSign`, `ScreenLantern`), which takes no room, so the seat
/// and the screen stay exactly as they are; it heals by itself when it is
/// back.
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) => const Positioned(
    left: 0,
    top: 0,
    child: LostSign(spoken: BannerCopy.offline),
  );
}
