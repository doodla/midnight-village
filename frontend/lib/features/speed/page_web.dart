import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Calls [then] once for every picture the screen could show, until it says
/// false. Not a Flutter ticker: that would ask for pictures of its own, and
/// a still screen would count as a moving one.
void eachPicture(bool Function(double now) then) {
  late final JSFunction step;
  // The next is asked for first, so a finger is moved before Flutter draws.
  step = (double _) {
    final next = web.window.requestAnimationFrame(step);
    if (!then(web.window.performance.now())) {
      web.window.cancelAnimationFrame(next);
    }
  }.toJS;
  web.window.requestAnimationFrame(step);
}

/// What the phone had of this build before this visit, as far as a page can
/// tell. A file that took fewer bytes over the line than it has came from the
/// phone itself: none, or the server's word that it has not changed.
Map<String, Object?> visitFacts() {
  final facts = <String, Object?>{};
  try {
    final nav = web.window.navigator as JSObject;
    final workers = nav.getProperty<web.ServiceWorkerContainer?>(
      'serviceWorker'.toJS,
    );
    facts['worker_in_control'] = workers?.controller != null;
    var files = 0, kept = 0, bytes = 0;
    bool? codeKept;
    for (final entry
        in web.window.performance.getEntriesByType('resource').toDart) {
      final file = entry as web.PerformanceResourceTiming;
      files++;
      bytes += file.transferSize;
      final own =
          file.transferSize == 0 || file.transferSize < file.encodedBodySize;
      if (own) kept++;
      if (RegExp(
        r'/main\.dart\.(js|wasm)$',
      ).hasMatch(Uri.parse(file.name).path)) {
        codeKept = own;
      }
    }
    facts.addAll({
      'code_kept': codeKept,
      'files': files,
      'files_kept': kept,
      'bytes_fetched': bytes,
    });
  } catch (_) {}
  return facts;
}

/// Leaves the result where a program driving the browser finds it
/// (`just speed-lab`).
void tellPage(String json) =>
    (web.window as JSObject).setProperty('mvSpeedRun'.toJS, json.toJS);

web.Storage _storage(bool phone) =>
    phone ? web.window.localStorage : web.window.sessionStorage;

/// What this tab, or the [phone] for good, has under [name].
String? kept(String name, {bool phone = false}) {
  try {
    return _storage(phone).getItem(name);
  } catch (_) {
    return null;
  }
}

/// Keeps [text] there, or nothing. A browser may refuse: [kept] tells.
void keep(String name, String? text, {bool phone = false}) {
  try {
    text == null
        ? _storage(phone).removeItem(name)
        : _storage(phone).setItem(name, text);
  } catch (_) {}
}

void loadAgain() => web.window.location.reload();
