import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Draws a part from what it shows, and from nothing else.
typedef DrawPart<T> = Widget Function(BuildContext context, T shows);

/// A part that is built again only when what it [shows] changes.
///
/// [build] draws it from [shows] alone, so nothing it draws can be left out of
/// the comparison: hand it a function that reads no field of its own while it
/// builds. A callback reads what it needs when it is called. A closure made
/// anew by the parent's build is a new part, and is built again.
///
/// [shows] is compared by value: a list, a set or a map item by item, a record
/// field by field with `==` (a list in one is the same only when it is that very
/// list, so it is built again too often, never too seldom).
class KeptPart<T> extends StatefulWidget {
  const KeptPart({super.key, required this.shows, required this.build});

  final T shows;
  final DrawPart<T> build;

  @override
  State<KeptPart<T>> createState() => _KeptPartState<T>();
}

class _KeptPartState<T> extends State<KeptPart<T>> with _Keeps<T, KeptPart<T>> {
  @override
  Widget build(BuildContext context) => _keep(widget.shows, widget.build);
}

/// The page [PartOf]s read: put over a page that stays the same widget, so a
/// new value reaches the parts that show it and nothing between them.
class PageOf<P> extends InheritedWidget {
  const PageOf({super.key, required this.page, required super.child});

  final P page;

  @override
  bool updateShouldNotify(PageOf<P> old) => true;
}

/// A [KeptPart] of the page [P] above it ([PageOf]): [read] says what it shows
/// of the page, each time the page is built.
class PartOf<P, T> extends StatefulWidget {
  const PartOf({super.key, required this.read, required this.build});

  final T Function(P page) read;
  final DrawPart<T> build;

  @override
  State<PartOf<P, T>> createState() => _PartOfState<P, T>();
}

class _PartOfState<P, T> extends State<PartOf<P, T>>
    with _Keeps<T, PartOf<P, T>> {
  @override
  Widget build(BuildContext context) => _keep(
    widget.read(context.dependOnInheritedWidgetOfExactType<PageOf<P>>()!.page),
    widget.build,
  );
}

mixin _Keeps<T, W extends StatefulWidget> on State<W> {
  (T, DrawPart<T>)? _of;
  late Widget _drawn;

  /// The very same widget is not built again; the [Builder]'s own context
  /// keeps it true to the skin, the text size and the phone.
  Widget _keep(T shows, DrawPart<T> build) {
    if (_of case (
      final before,
      final by,
    ) when by == build && _same(before, shows)) {
      return _drawn;
    }
    _of = (shows, build);
    return _drawn = Builder(builder: (context) => build(context, shows));
  }

  @override
  void reassemble() {
    super.reassemble();
    _of = null;
  }

  static bool _same(Object? a, Object? b) => switch ((a, b)) {
    (final List<Object?> a, final List<Object?> b) => listEquals(a, b),
    (final Set<Object?> a, final Set<Object?> b) => setEquals(a, b),
    (final Map<Object?, Object?> a, final Map<Object?, Object?> b) => mapEquals(
      a,
      b,
    ),
    _ => a == b,
  };
}
