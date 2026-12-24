import 'package:flutter/widgets.dart';

/// The pieces that stand through every change that leaves them standing (the
/// board's felt and wood, the cobbles, the light behind them): each one widget,
/// alive and drawn once, handed from screen to screen (`SceneSwitcher`). They
/// belong to no screen: the one shown holds them.
class StayKeys {
  final _keys = <Object, GlobalKey>{};

  GlobalKey _of(Object name) => _keys.putIfAbsent(name, GlobalKey.new);
}

/// Told to a screen: the pieces it holds ([keys]; none: it draws its own, in
/// place), and whether they stand on the other screen for now ([hollow]).
class StayScope extends InheritedWidget {
  const StayScope({
    super.key,
    required this.keys,
    required this.hollow,
    required super.child,
  });

  final StayKeys? keys;
  final bool hollow;

  @override
  bool updateShouldNotify(StayScope old) =>
      keys != old.keys || hollow != old.hollow;
}

/// A piece of a screen the next one has too, in the same place ([name], one
/// of each on a screen). A change that leaves its place standing
/// (`PhaseChange.stands`) hands the piece on as it is: its state kept, not
/// laid out or drawn again; [child] is then the arriving screen's own values
/// for it. It fills its place, which the screen sets, so a screen is laid out
/// the same with the piece or without it.
class Stays extends StatelessWidget {
  const Stays({super.key, required this.name, required this.child});

  final Object name;
  final Widget child;

  /// Whether this screen's pieces stand on the other one for now.
  static bool away(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StayScope>()?.hollow ?? false;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<StayScope>();
    final keys = scope?.keys;
    if (keys == null) return child;
    return SizedBox.expand(
      child: scope!.hollow
          ? null
          : RepaintBoundary(key: keys._of(name), child: child),
    );
  }
}
