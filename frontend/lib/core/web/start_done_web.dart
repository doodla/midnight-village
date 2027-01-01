import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// The engine can emit `flutter-first-frame` for a frame with no rendering
/// at all. Leave the launch mark behind the view until a picture has
/// actually been rasterized. It never covers the app or takes a tap.
void webFirstPicture() => web.document.getElementById('launch')?.remove();

@JS('mvStarted')
external JSFunction? get _started;

/// Tells the page the app's own start is in (its first picture and the
/// secrets' art: `SkinLoader.prepare`). On a first visit the page then
/// registers Flutter's service worker for the next visits
/// (`web/flutter_bootstrap.js`), whose install fills its cache: done
/// any sooner, it competes with the start on a slow line.
void webStartDone() => _started?.callAsFunction();
