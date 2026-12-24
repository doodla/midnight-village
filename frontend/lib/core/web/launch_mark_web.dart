import 'dart:js_interop';

@JS('mvScreenDrawn')
external JSFunction? get _drawn;

/// Tells the page the app's first screen is drawn: its launch mark, which
/// lay over the app until then, goes (`web/flutter_bootstrap.js`).
void liftLaunchMark() => _drawn?.callAsFunction();
