import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Round the screens: whether a secret's face is up on one of them (held, or a
/// result that opened by itself). Every `HoldToReveal` says so, as does a card
/// carried over from the night's board to the morning (`NightCardOver`), and
/// what is laid over the screens (the settings' cog) keeps out of its way.
class FacesUp extends InheritedWidget {
  const FacesUp({super.key, required this.faces, required super.child});

  final FacesUpNow faces;

  static FacesUpNow? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FacesUp>()?.faces;

  @override
  bool updateShouldNotify(FacesUp old) => faces != old.faces;
}

/// Round the screens: whether a page that is no route lies over all of them
/// ([over]: "Show the code"). To a `HoldToReveal` it is what a route over its
/// screen is: a face goes, none comes, and it does not come up again after.
class PageOver extends InheritedWidget {
  const PageOver({
    super.key,
    required this.over,
    this.whole = false,
    required super.child,
  });

  final bool over;

  /// The page is all there: nothing of the screens shows through it.
  final bool whole;

  /// Whether such a page, or another route (a dialog, a sheet, the next
  /// screen), lies over [context]'s.
  static bool covers(BuildContext context) =>
      ModalRoute.of(context)?.isCurrent == false ||
      (context.dependOnInheritedWidgetOfExactType<PageOver>()?.over ?? false);

  @override
  bool updateShouldNotify(PageOver old) =>
      over != old.over || whole != old.whole;
}

/// Round a screen a [PageOver] may lie over: while the page is [PageOver.whole]
/// the screen is laid out and goes on, but is not drawn.
class UnderPage extends StatelessWidget {
  const UnderPage({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage:
        context.dependOnInheritedWidgetOfExactType<PageOver>()?.whole ?? false,
    child: child,
  );
}

/// The faces up now; [changed] is never called while the tree is built.
class FacesUpNow {
  FacesUpNow(this.changed);

  final VoidCallback changed;
  final _up = <Object>{};

  bool get any => _up.isNotEmpty;

  void tell(Object who, {required bool up}) {
    if (!(up ? _up.add(who) : _up.remove(who))) return;
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      return changed();
    }
    binding.addPostFrameCallback((_) => changed());
  }
}
