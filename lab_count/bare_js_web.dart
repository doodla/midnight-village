import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('performance.timeOrigin')
external double get _origin;
@JS('performance.now')
external double _now();
double bareOrigin() => _origin;
double bareNow() => _origin + _now();
void bareSay(String name, String text) =>
    globalContext.setProperty(name.toJS, text.toJS);
