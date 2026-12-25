import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
/// the host then waits. The tune is first asked for at a quiet moment: no
/// picture on its way and nothing touched for [quiet], so it is never opened,
/// fetched or decoded beside a tap or a change of screen. Nothing waits for it.
///
/// A phone put away gives the tune up, and asks for it again once the server
/// has said that the table is still waiting: the deal may have come meanwhile.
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

  /// Armed in a talk with a clock: until its heart begins, then until 0.
  Timer? _heart;

  /// The clock the talk counts by, and when it runs out.
  ProviderSubscription<DateTime?>? _clock;
  LiveGameNotifier? _game;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
      }, fireImmediately: true);
  }

  /// What plays for as long as the server names [screen]. The card and the
  /// night board are one night: a change between them would tell.
  static ThemeVariant? _pieceOf(AppScreen? screen) => switch (screen) {
    AppScreen.table || AppScreen.deck => ThemeVariant.table,
    AppScreen.yourCard || AppScreen.nightBoard => ThemeVariant.night,
    _ => null,
  };

  /// Only [AppLifecycleState.resumed] is back: the browser may say `inactive`
  /// (the focus went) of a page already hidden.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _away = state != AppLifecycleState.resumed;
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
    final piece = _away ? null : _pieceOf(screen);
    _follow(_away || screen != AppScreen.talk ? null : _gameId);
    if (piece == null) {
      _rest();
      if (!_away && screen == AppScreen.talk) return _talk();
      _hush();
    } else if (_plays != null && _quiet == null) {
      // It plays already: the next stage's piece follows at once.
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

  void _play(ThemeVariant? piece) {
    _dawn?.cancel();
    _dawn = null;
    _plays = piece;
    _theme.set(piece);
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
      liveGameProvider(gameId).select((game) => game.value?.me.deadline),
      (_, _) => _armHeart(),
    );
    _armHeart();
  }

  /// Told of a new end, or the clock re-read: the heart is timed again. One
  /// that has begun beats on, unless there is more time again than it lasts.
  void _armHeart() {
    final deadline = _clock?.read();
    final left = deadline == null ? null : _game!.untilServer(deadline);
    _heart?.cancel();
    _heart = null;
    final beats = _plays == ThemeVariant.heart;
    final wait = left == null ? null : left - Sounds.heart;
    if (wait != null && wait > (beats ? TableSound.quiet : Duration.zero)) {
      if (beats) _hush();
      _heart = Timer(wait, () {
        _play(ThemeVariant.heart);
        // Not touched since the page was opened: no touch starts it late.
        if (!_theme.quiet()) return _hush();
        _heart = Timer(Sounds.heart, _hush);
      });
    } else if (beats) {
      if (left == null || left <= Duration.zero) return _hush();
      _heart = Timer(left, _hush);
    }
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
    _follow(null);
    _theme.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
