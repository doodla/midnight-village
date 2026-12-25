import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/sleep/table_sleep_provider.dart';
import '../../../../design_system/feel/sounds.dart';
import '../../../lobby/presentation/where_am_i_provider.dart';
import '../../domain/screen_table.dart';
import '../live_game.dart';
import '../table_screen.dart';

/// The theme's one owner (`Sounds.claimTheme`): maps the stage the SERVER
/// names to the music, never the screen drawn. The night board may stay up
/// past the dawn while a card is open on it, and music that waited for it
/// would tell the table so.
///
/// The tune plays at the table (02, 03), sinks to its low strings for the
/// whole night (the same through every window, whoever acts), and at the dawn
/// comes back to light for [Sounds.dawn], then leaves the talk its quiet. A
/// talk with a clock ends in a heart ([Sounds.heart]), still at 0 however long
/// the host then waits. The vote is the strings trembling, until the end board
/// turns its first card ([Sounds.verdict]). The tune is first asked for at a
/// quiet moment: no picture on its way and nothing touched for [quiet], so it
/// is never opened, fetched or decoded beside a tap or a change of screen.
/// Nothing waits for it.
///
/// A phone put away gives the tune up, and asks for it again once the server
/// has said that the table is still waiting: the deal may have come meanwhile.
/// A table that sleeps is silent.
class TableSound extends ConsumerStatefulWidget {
  const TableSound({super.key, this.child = const SizedBox.shrink()});

  final Widget child;

  static const quiet = Duration(seconds: 1);

  @override
  ConsumerState<TableSound> createState() => _TableSoundState();
}

class _TableSoundState extends ConsumerState<TableSound>
    with WidgetsBindingObserver {
  final _theme = Sounds.claimTheme();

  /// Armed while the tune waits for its quiet moment.
  Timer? _quiet;

  /// The fingers down now (seen while [_quiet] is armed).
  final _down = <int>{};

  bool _away = false;

  /// Armed from the dawn until the tune leaves the talk.
  Timer? _dawn;

  /// Armed on the end board, for one that never says its first card is turned.
  Timer? _verdict;

  /// Armed in a talk with a clock: until its heart begins, then until 0.
  Timer? _heart;

  /// The end the heart beats towards.
  DateTime? _end;

  /// Armed when the phone is taken up again: the server's clock is not read
  /// before the game has told it that the phone slept (`ServerClock.cameBack`),
  /// or the sleep would be taken for a phone's clock set anew.
  Timer? _back;

  /// The clock the talk counts by, and when it runs out.
  ProviderSubscription<({DateTime? began, DateTime? end})>? _clock;
  LiveGameNotifier? _game;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _theme.verdict = ({required hanged}) {
      if (_plays != ThemeVariant.vote) return;
      _verdict?.cancel();
      _verdict = null;
      _plays = null;
      hanged ? _theme.fall() : _theme.set(null);
    };
    ref
      ..listenManual(
        myTableProvider.select((table) => table.value?.lobbyCode),
        // Not inside a build, where a read may tell of it: the switch redraws.
        (_, table) => scheduleMicrotask(() => _theme.at(table)),
        fireImmediately: true,
      )
      ..listenManual(tableScreenProvider.select((at) => at.value), (_, at) {
        // No stage named yet: what plays goes on until one is.
        if (at != null && !at.stageKnown) return;
        final screen = at?.screen;
        _stage(screen);
        // The soundboard is the talk's: the old screen stands a moment more.
        if (screen != AppScreen.talk) scheduleMicrotask(Sounds.leaveBoard);
      }, fireImmediately: true)
      ..listenManual(tableAsleepProvider, (_, _) => _stage(_named));
  }

  /// What plays for as long as the server names [screen]. The card and the
  /// night board are one night: a change between them would tell.
  static ThemeVariant? _pieceOf(AppScreen? screen) => switch (screen) {
    AppScreen.table || AppScreen.deck => ThemeVariant.table,
    AppScreen.yourCard || AppScreen.nightBoard => ThemeVariant.night,
    AppScreen.vote => ThemeVariant.vote,
    _ => null,
  };

  /// Only [AppLifecycleState.resumed] is back: the browser may say `inactive`
  /// (the focus went) of a page already hidden.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    final wasAway = _away;
    _away = state != AppLifecycleState.resumed;
    if (_away || wasAway) _back?.cancel();
    if (_away) _back = null;
    if (wasAway && !_away) {
      _back = Timer(TableSound.quiet, () {
        _back = null;
        _stage(_named);
      });
    }
    _stage(_named);
  }

  /// The stage the server names; null: none, or none yet.
  AppScreen? get _named => switch (ref.read(tableScreenProvider).value) {
    final at? when at.stageKnown => at.screen,
    _ => null,
  };

  /// Whether the server is being asked where this phone is, or did not say.
  bool get _unsure {
    final table = ref.read(myTableProvider);
    final at = ref.read(tableScreenProvider).value;
    return table.isLoading || table.hasError || !(at?.stageKnown ?? true);
  }

  void _stage(AppScreen? screen) {
    final silent = _away || ref.read(tableAsleepProvider);
    final piece = silent ? null : _pieceOf(screen);
    final counts = !_away && _back == null && screen == AppScreen.talk;
    _follow(counts ? _gameId : null);
    if (piece == null) {
      _rest();
      if (!_away && screen == AppScreen.talk) return _talk();
      if (!_away && screen == AppScreen.end && _plays == ThemeVariant.vote) {
        // Until the first card is turned: this phone's board says when.
        _verdict ??= Timer(Sounds.overEnd, _hush);
        return;
      }
      _hush();
    } else if (_quiet == null &&
        (_plays != null ||
            (_back == null && !_unsure && _theme.ready(piece)))) {
      // It plays already, or is in memory: the stage's piece comes at once.
      _play(piece);
    } else if (_quiet == null) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
      _arm();
    } else if (_plays != null && _plays != piece) {
      // It waits for the page's first touch still, with the last stage's.
      _hush();
    }
  }

  ThemeVariant? _plays;

  void _play(ThemeVariant? piece, {Duration Function()? into}) {
    _dawn?.cancel();
    _dawn = null;
    _verdict?.cancel();
    _verdict = null;
    _plays = piece;
    _theme.set(piece, into: into);
  }

  void _hush() => _play(null);

  /// The night that was heard ends in light; a phone that comes to the talk
  /// any other way hears nothing.
  void _talk() {
    if (_dawn != null || _plays == ThemeVariant.heart) return;
    if (_theme.playing != ThemeVariant.night) return _hush();
    _play(ThemeVariant.dawn);
    _dawn = Timer(Sounds.dawn, _hush);
  }

  String? get _gameId => ref.read(tableScreenProvider).value?.gameId;

  /// The clock of [gameId]'s talk, for as long as it is the talk (null: none).
  void _follow(String? gameId) {
    final game = gameId == null
        ? null
        : ref.read(liveGameProvider(gameId).notifier);
    if (identical(game, _game)) return;
    _heart?.cancel();
    _heart = null;
    _clock?.close();
    _clock = null;
    _game?.clockMoved.removeListener(_armHeart);
    _game = game;
    if (gameId == null) return;
    game!.clockMoved.addListener(_armHeart);
    _clock = ref.listenManual(
      liveGameProvider(gameId).select((game) {
        final me = game.value?.me;
        return (began: me?.stageStartedAt, end: me?.deadline);
      }),
      (_, _) => _armHeart(),
    );
    _armHeart();
  }

  /// Told of a new end, or the clock re-read: the heart is timed again. One
  /// that beats goes on to its own end; for another it stops. A phone that
  /// comes when it is on joins it where it is.
  void _armHeart() {
    final talk = _clock?.read();
    final end = talk?.end;
    _heart?.cancel();
    _heart = null;
    if (_plays == ThemeVariant.heart && end != _end) _hush();
    if (end == null) return;
    final game = _game!;
    final left = game.untilServer(end);
    // The server's time is not known yet: [LiveGameNotifier.clockMoved] tells.
    if (left == null) return;
    if (left <= Duration.zero) {
      if (_plays == ThemeVariant.heart) _hush();
      return;
    }
    final began = talk!.began;
    final share = began == null
        ? Sounds.heart
        : end.difference(began) * Sounds.heartShare;
    final wait = left - (share < Sounds.heart ? share : Sounds.heart);
    if (wait > Duration.zero && _plays != ThemeVariant.heart) {
      _heart = Timer(wait, _armHeart);
      return;
    }
    // Not in memory (the page was opened in this talk): no heart, rather than
    // a tune fetched beside a tap.
    if (_plays != ThemeVariant.heart && !_theme.ready(ThemeVariant.heart)) {
      return;
    }
    _end = end;
    _play(
      ThemeVariant.heart,
      into: () => Sounds.heart - (game.untilServer(end) ?? left),
    );
    _heart = Timer(left, _hush);
  }

  void _touched(PointerEvent event) {
    if (event is PointerDownEvent) {
      _down.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down.remove(event.pointer);
    }
    _arm();
  }

  void _arm() {
    _quiet?.cancel();
    _quiet = Timer(TableSound.quiet, () {
      final drawing = PaintingBinding.instance.imageCache.pendingImageCount > 0;
      if (drawing || _down.isNotEmpty || _unsure) return _arm();
      final piece = _pieceOf(_named);
      if (piece == null) return _rest();
      _play(piece);
      // Not touched since the page was opened: the quiet after a touch.
      if (_theme.quiet()) _rest();
    });
  }

  void _rest() {
    if (_quiet == null) return;
    _quiet!.cancel();
    _quiet = null;
    _down.clear();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _rest();
    _dawn?.cancel();
    _verdict?.cancel();
    _back?.cancel();
    _follow(null);
    _theme.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
