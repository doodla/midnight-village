import 'package:flutter/widgets.dart';

/// Where the screen's main button lies, for what is laid over it from outside
/// the screen (the paper of a table that sleeps). A screen marks its button's
/// place with [MainPlace]; none marked, there is none.
class MainPlaces {
  final _marks = <BuildContext>[];

  /// The place in [over]'s own coordinates; null when no screen marks one, or
  /// it is not wholly on [over]. Of two screens changing over, the arriving
  /// one's. Only after a frame is laid out.
  Rect? within(RenderBox over) {
    final box = _marks.lastOrNull?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final at = MatrixUtils.transformRect(
      box.getTransformTo(over),
      Offset.zero & box.size,
    );
    final all = Offset.zero & over.size;
    return all.expandToInclude(at) == all ? at : null;
  }
}

/// Hands the screens below it their [places].
class MainPlacesScope extends InheritedWidget {
  const MainPlacesScope({
    super.key,
    required this.places,
    required super.child,
  });

  final MainPlaces places;

  @override
  bool updateShouldNotify(MainPlacesScope old) => old.places != places;
}

/// Marks [child] as lying where the screen's main button does.
class MainPlace extends StatefulWidget {
  const MainPlace({super.key, required this.child});

  final Widget child;

  @override
  State<MainPlace> createState() => _MainPlaceState();
}

class _MainPlaceState extends State<MainPlace> {
  MainPlaces? _places;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final places = context
        .dependOnInheritedWidgetOfExactType<MainPlacesScope>()
        ?.places;
    if (places == _places) return;
    _places?._marks.remove(context);
    _places = places?.._marks.add(context);
  }

  @override
  void dispose() {
    _places?._marks.remove(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
