import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Marks a layer that lies over the whole screen until one touch puts it
/// away: the first touch anywhere does only that, and what was under it can
/// be reached from the next.
///
/// It draws nothing and changes nothing. It is the kit saying so, where the
/// screen rules can read it (`test/helpers/screen_sweep.dart`): such a layer
/// may lie on the main action, as what a hold shows may, and the rules then
/// ask the one thing that makes that fair: one touch anywhere puts it away,
/// and the main action is reached after it.
///
/// [except] names a part under it, if any at that moment, that takes its own
/// touches: the button that says where putting the layer away leads.
class UntilTouched extends StatelessWidget {
  const UntilTouched({super.key, this.except, required this.child});

  /// Asked as a finger lands.
  final RenderBox? Function()? except;
  final Widget child;

  @override
  Widget build(BuildContext context) => switch (except) {
    final except? => _Around(except: except, child: child),
    null => child,
  };
}

class _Around extends SingleChildRenderObjectWidget {
  const _Around({required this.except, super.child});

  final RenderBox? Function() except;

  @override
  _RenderAround createRenderObject(BuildContext context) =>
      _RenderAround(except);

  @override
  void updateRenderObject(BuildContext context, _RenderAround renderObject) =>
      renderObject.except = except;
}

class _RenderAround extends RenderProxyBox {
  _RenderAround(this.except);

  RenderBox? Function() except;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final part = except();
    if (part != null &&
        part.size.contains(part.globalToLocal(localToGlobal(position)))) {
      return false;
    }
    return super.hitTest(result, position: position);
  }
}
