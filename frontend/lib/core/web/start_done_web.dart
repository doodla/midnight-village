import 'dart:js_interop';

@JS('mvStarted')
external JSFunction? get _started;

/// Tells the page the app's own start is in (its first picture drawn and the
/// secrets' art read, or decoded too: `SkinLoader.prepare`). On a first visit
/// the page then registers Flutter's service worker for the next visits
/// (`web/flutter_bootstrap.js`), whose install fills its cache: done
/// any sooner, it competes with the start on a slow line.
void webStartDone() => _started?.callAsFunction();
