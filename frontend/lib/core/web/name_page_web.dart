import 'dart:js_interop';

import '../perf/on_glass.dart';
import 'name_page_stub.dart' show NamePage;

export 'name_page_stub.dart' show NamePage;

@JS('mvNamePage')
external _Page? get _page;

extension type _Page._(JSObject _) implements JSObject {
  external JSPromise<JSString> get name;
  external void taken();
  external void close();
}

/// The page's own name field (`web/index.html`), while it lies over the app:
/// a table's link opened on a phone the game does not know. Null on any
/// other open.
NamePage? openNamePage() {
  final page = _page;
  return page == null ? null : _WebNamePage(page);
}

class _WebNamePage implements NamePage {
  _WebNamePage(this._over);

  final _Page _over;

  @override
  Future<String> get name => _over.name.toDart.then((n) => n.toDart);

  @override
  void taken() => _over.taken();

  @override
  Future<void> close() async {
    await onGlass();
    _over.close();
  }
}
