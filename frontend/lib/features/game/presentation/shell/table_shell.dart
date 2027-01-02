import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/logging/app_logger.dart';
import '../../../../core/healing/healing.dart';
import '../../../../core/wakelock/wakelock_service.dart';
import '../../../../design_system/feel/card_flight.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/night/night_board.dart' show BoardKeep;
import '../../../../design_system/primitives/art_precache.dart';
import '../../../../design_system/primitives/scene_switcher.dart';
import '../../../../design_system/primitives/layered_art.dart' show SceneLead;
import '../../../../design_system/primitives/sky_stage.dart';
import '../../../../design_system/skin/card_back.dart';
import '../../../../design_system/skin/card_back_scope.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../../../design_system/village/village_scope.dart';
import '../../../lobby/domain/lobby_state.dart';
import '../../../lobby/presentation/at_table_screen.dart';
import '../../../lobby/presentation/deal_heard.dart';
import '../../../lobby/presentation/deck_screen.dart';
import '../../../lobby/presentation/join_screen.dart';
import '../../../lobby/presentation/lobby_notifier.dart';
import '../../../lobby/presentation/where_am_i_provider.dart';
import '../../domain/game_me.dart' show GamePhase;
import '../../domain/screen_table.dart';
import '../card_back_provider.dart';
import '../live_game.dart';
import '../table_screen.dart';
import 'board_turn.dart';
import 'art_ahead.dart';
import 'end_screen.dart';
import 'night_screen.dart';
import 'offline_banner.dart';
import 'table_changes.dart';
import 'table_homes.dart';
import 'table_sound.dart';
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
///   fade ([Motion.settle]) unless declared otherwise; five changes the
///   whole table shares, each over the sky's stage (`SkyStage`): the deal to
///   the card (nightfall, [Motion.nightfall]), the night to the talk (dawn,
///   [Motion.dawn]), the talk to the vote (the sun steps on,
///   [Motion.voteOpens]), the vote to the end board (dusk,
///   [Motion.voteEnds]) and that to the table again ([Motion.playAgain]): the leaving screen folds away over the stage and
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
/// - The night board stays on its turn past the turn's window, into the next
///   one, exactly while a card is open on it, or the results its Choose waits
///   for have come and will open one ([NightBoard.onKeep]). It is drawn from
///   the turn's own view with the night's latest results; the touch lets the
///   screen the table names come. Results with nothing new for that turn (a
///   pass) let it go at once.
/// - Morning comes to every phone at once: the talk takes over the card the
///   board has open, or what the night's end tells ([BoardTurn.card]).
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

  String? _artWarmFor;
  VoidCallback? _releaseGameArt;

  /// The night board that is up, and what it hands on.
  final _turn = BoardTurn();

  /// The board was up past its turn with a card open: inside the night only
  /// the player's touch puts that away, and it brings the next screen. The
  /// talk comes by itself, the card over it.
  var _keptOpen = false;

  void _keep(BoardKeep keeps) {
    // A board on its way out says nothing more.
    if (!mounted || keeps == _turn.keeps || _last?.screen == AppScreen.talk) {
      return;
    }
    if (_turn.keep(keeps, ref.read(clockProvider)())) setState(() {});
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
  /// found: its stage ([SkyStage.art]) and 04's village, which decodes to the
  /// same pictures as the one behind 05 and 06 (an app opened mid-night shows
  /// it first). Not awaited: the app does not start slower for it. When the
  /// shell first shows, since the deal comes to every phone (the table has no
  /// game to decode ahead for).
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

  /// Start from the table's game, even while its stage is still unknown.
  /// Join any outstanding reads before letting go of the previous game.
  void _warmGame(String? gameId) {
    if (_artWarmFor == gameId) return;
    _artWarmFor = gameId;
    final old = _releaseGameArt;
    if (gameId == null) {
      old?.call();
      _releaseGameArt = null;
      return;
    }
    final wolf = ref.read(gameWerewolfPortraitProvider(gameId));
    final back = ref.read(gameCardBackProvider(gameId));
    _releaseGameArt = warmGameArt(
      context.skin,
      bundle: DefaultAssetBundle.of(context),
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      back: back,
      wolf: wolf,
    );
    old?.call();
    if (wolf == WerewolfPortrait.fallback && back == CardBack.fallback) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _artWarmFor != gameId) return;
      if (wolf != WerewolfPortrait.fallback) {
        unawaited(precacheWerewolf(context, wolf));
      }
      if (back != CardBack.fallback) unawaited(precacheCardBack(context, back));
    });
  }

  /// The screen whose [ArtAhead] is being decoded; a new one stops it.
  String? _aheadFor;

  /// [ArtAhead] for the screen up now, once per screen of a game (again when
  /// the table's practice players are switched on), from the frame after it
  /// shows.
  void _warmAhead(TableScreen shown, LiveGame? game) {
    final me = game?.me;
    final gameId = shown.gameId;
    final practice = _practiceAt(shown.screen);
    final key = '${shown.screen.name}|$gameId|${me?.playerId}|$practice';
    if (_aheadFor == key) return;
    _aheadFor = key;
    final wolf = gameId == null
        ? WerewolfPortrait.fallback
        : ref.read(gameWerewolfPortraitProvider(gameId));
    final uses = ArtAhead.of(
      shown.screen,
      me,
      context.skin,
      wolf,
      practice: practice,
    );
    if (uses.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        precacheArt(
          uses,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          bundle: DefaultAssetBundle.of(context),
          paced: true,
          together: ArtAhead.atTable(shown.screen),
          stop: () => !mounted || _aheadFor != key,
        ),
      );
    });
  }

  /// Whether practice players may sit at the table [screen] shows (02, 03);
  /// null until the table is read, and off those screens.
  bool? _practiceAt(AppScreen screen) {
    if (!ArtAhead.atTable(screen)) return null;
    final code = ref.watch(myTableProvider.select((t) => t.value?.lobbyCode));
    if (code == null) return null;
    return ref.watch(lobbyProvider(code).select((l) => l.value?.practiceOn));
  }

  @override
  void dispose() {
    _releaseGameArt?.call();
    WidgetsBinding.instance.removeObserver(this);
    _keepAwake(_wakelock.disable(this));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The platform drops the lock in the background. (The game fetches
    // again on resume by itself: `appResumesProvider`.)
    if (state == AppLifecycleState.resumed) _keepAwake(_wakelock.enable(this));
    if (state != AppLifecycleState.resumed) _turn.link.appLeft();
    if (_turn.gameId case final game?) {
      final live = ref.read(liveGameProvider(game).notifier);
      if (state == AppLifecycleState.resumed) live.cameBack();
      if (state == AppLifecycleState.hidden) live.wentAway();
    }
  }

  void _keepAwake(Future<void> call) => unawaited(
    call.catchError((Object e) => logger.d('Wakelock call failed: $e')),
  );

  @override
  Widget build(BuildContext context) {
    final named = ref.watch(tableScreenProvider).value;
    _warmGame(named?.gameId);
    final shown = _arrived(named);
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
    final (game, failing) = gameId == null
        ? (null, false)
        : ref.watch(
            liveGameProvider(
              gameId,
            ).select((reading) => (reading.value?.forTable, reading.hasError)),
          );
    if (shown != null) _warmAhead(shown, game);
    // The wait for a game's first `/me/`: failing is told in the wait's own
    // frame, with "Try again" to read it now.
    void readNow() {
      if (gameId != null) {
        unawaited(ref.read(liveGameProvider(gameId).notifier).refresh());
      }
    }

    // Offline: a screen is shown and the fetches that keep it true fail (a
    // socket refused while fetches work changes nothing on the screen, and
    // a fetch that fails with the socket up is no less a phone the server
    // cannot reach). The waits below say it in their own frame.
    final offline =
        shown != null && ((game?.fetchFailing ?? false) || tableFailing);
    _turn.named(
      shown?.screen,
      game?.me,
      missed:
          gameId != null &&
          ref.read(liveGameProvider(gameId).notifier).missedOpening,
    );
    final kept = shown == null ? null : _turn.kept(shown.screen, game?.me);
    final putAway =
        _keptOpen && kept == null && _turn.keeps == BoardKeep.nothing;
    _keptOpen = kept != null && _turn.keeps == BoardKeep.open;
    final (key, screen, held) = switch (shown) {
      _? when kept != null => (
        _turn.key!,
        NightScreen(
          gameId: gameId!,
          game: game,
          kept: kept,
          onKeep: _keep,
          offline: offline,
          onRetry: readNow,
          link: _turn.link,
        ),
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
      _ => _screen(
        shown,
        game,
        failing: failing,
        offline: offline,
        onRetry: readNow,
      ),
    };
    if (shown != null && kept == null) _turn.shown(shown, game?.me, key);
    final stage = (
      key: key,
      screen: kept != null ? _turn.screen : shown?.screen,
      onBoard: NightScreen.bold && screen is NightScreen,
    );
    // A night well on as this phone comes back to it does not fall again.
    PhaseChange changeBetween(_Stage from, _Stage to) => to.onBoard
        ? TableChanges.ontoBoard
        : from.onBoard
        ? PhaseChange.crossfade
        : to.screen == AppScreen.nightBoard &&
              _fromTable(from.screen) &&
              _missedDeal(gameId)
        ? PhaseChange.crossfade
        : TableChanges.between(from.screen, to.screen, held: held);
    return Stack(
      children: [
        const Positioned.fill(child: TableSound()),
        Positioned.fill(
          child: CardFlight<_Stage>(
            stage: stage,
            changeBetween: changeBetween,
            child: VillageScope(
              homes: _homes.now(ref, shown, game),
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
                    byHand: (from, to) => putAway && to.screen != AppScreen.talk
                        ? true
                        : TableChanges.byHand(from.screen, to.screen),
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
                        child: gameId == null
                            ? screen
                            : GameArtScope(child: screen),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (offline && !stage.onBoard) const OfflineBanner(),
      ],
    );
  }

  final _homes = TableHomes();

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
    required bool offline,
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
      // The painted board is one screen from before its `/me/` on: it waits
      // itself, and what comes lands on it.
      AppScreen.yourCard || AppScreen.nightBoard
          when NightScreen.bold &&
              gameId != null &&
              (shown.screen == AppScreen.nightBoard || night != null) =>
        (
          key,
          NightScreen(
            gameId: gameId,
            game: night,
            onKeep: _keep,
            failing: failing,
            offline: offline,
            onRetry: onRetry,
          ),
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
        '$key|${BoardTurn.open(night?.me) ? 'board' : 'wait'}',
        NightScreen(
          gameId: gameId,
          game: night,
          onKeep: _keep,
          link: _turn.link,
        ),
        night == null,
      ),
      AppScreen.talk when talk != null => (
        key,
        TalkScreen(game: talk, gameId: gameId!, card: _turn.card(gameId)),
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
        TalkWait(failing: failing, onRetry: onRetry, onDown: _turn.early),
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
}

/// Which screen the shell shows: its key (it changes with the screen, the
/// game and the player), the screen the table names, and whether it lies on the
/// painted board (`BoardStage`).
typedef _Stage = ({String key, AppScreen? screen, bool onBoard});
