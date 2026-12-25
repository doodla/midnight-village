import 'package:web/web.dart' as web;

/// `localStorage` cannot even be looked at, or the page has no WebCrypto (not
/// served securely). Only a look: a full storage still holds what is saved.
bool refusesStorage() {
  try {
    web.window.localStorage.getItem('mv');
    return !web.window.isSecureContext;
  } catch (_) {
    return true;
  }
}
