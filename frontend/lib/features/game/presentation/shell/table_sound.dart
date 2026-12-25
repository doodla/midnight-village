import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../design_system/feel/sounds.dart';
import '../../../lobby/presentation/where_am_i_provider.dart';
import '../../domain/screen_table.dart';
import '../table_screen.dart';

/// The theme's one owner (`Sounds.claimTheme`): maps the stage the SERVER
/// names to the music, never the screen drawn. The night board may stay up
/// past the dawn while a card is open on it, and music that waited for it
/// would tell the table so.
///
/// The tune plays at the table (02, 03) and nowhere else yet. It is first
/// asked for at a quiet moment there: no picture on its way and nothing
/// touched for [quiet], so it is never opened, fetched or decoded beside a tap
/// or a change of screen. Nothing waits for it.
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
      ..listenManual(tableScreenProvider.select((at) => at.value?.screen), (
        _,
        screen,
      ) {
        _stage(screen);
        // The soundboard is the talk's: the old screen stands a moment more.
        if (screen != AppScreen.talk) scheduleMicrotask(Sounds.leaveBoard);
      }, fireImmediately: true);
  }

  static bool _atTable(AppScreen? screen) =>
      screen == AppScreen.table || screen == AppScreen.deck;

  /// Only [AppLifecycleState.resumed] is back: the browser may say `inactive`
  /// (the focus went) of a page already hidden.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) return;
    _away = state != AppLifecycleState.resumed;
    _stage(ref.read(tableScreenProvider).value?.screen);
  }

  /// Whether the server is being asked where this phone is, or did not say.
  bool get _unsure {
    final table = ref.read(myTableProvider);
    return table.isLoading || table.hasError;
  }

  void _stage(AppScreen? screen) {
    if (_away || !_atTable(screen)) {
      _rest();
      _theme.set(null);
    } else if (_quiet == null) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
      _arm();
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
      _theme.set(ThemeVariant.table);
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
    _theme.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
