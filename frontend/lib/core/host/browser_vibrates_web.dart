import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Whether this browser has the call that vibrates (`navigator.vibrate`).
bool browserVibrates() => web.window.navigator.has('vibrate');
