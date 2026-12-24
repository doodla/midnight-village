import 'dart:js_interop';

@JS('mvPlace')
external JSFunction? get _place;

@JS('mvRename')
external JSFunction? get _rename;

/// Tells the page what the app shows now (`table` once 02 is drawn with its
/// people), so the plain page laid over it for a scanned link gives way
/// (`web/village_front.html`). Nothing listens on any other open.
void tellFront(String place) => _place?.callAsFunction(null, place.toJS);

/// The player's own row was tapped: the page's own field is laid over the
/// name at the given place on screen. False: no page to ask.
bool askFrontForName(String name, double x, double y, double w, double h) {
  final ask = _rename;
  if (ask == null) return false;
  ask.callAsFunction(null, name.toJS, [x.toJS, y.toJS, w.toJS, h.toJS].toJS);
  return true;
}
