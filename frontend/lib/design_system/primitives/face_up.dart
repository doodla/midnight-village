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
