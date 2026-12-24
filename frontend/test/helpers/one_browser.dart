import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:mocktail/mocktail.dart';

/// A token as the server writes them: whose it is, and when it ends.
String tokenOf(int user, String which, {DateTime? ends}) {
  String part(Object value) =>
      base64Url.encode(utf8.encode(json.encode(value))).replaceAll('=', '');
  final claims = {
    'user_id': '$user',
    'n': which,
    if (ends != null) 'exp': ends.millisecondsSinceEpoch ~/ 1000,
  };
  return '${part({'alg': 'HS256'})}.${part(claims)}.s';
}

/// One browser's saved sign-in, shared by its tabs ([tab]): a write in one tab
/// tells the others, never the tab that wrote (the browser's `storage` event).
class OneBrowser {
  OneBrowser([Map<String, String>? saved]) : saved = {...?saved};

  final Map<String, String> saved;
  final _tabs = <Tab>[];

  Tab tab() {
    final tab = Tab._(this);
    _tabs.add(tab);
    return tab;
  }

  /// [user]'s whole sign-in, saved as a tab does: one key after another.
  static Map<String, String> signIn(int user, String name, {DateTime? ends}) =>
      {
        'access_token': tokenOf(user, 'access', ends: ends),
        'refresh_token': tokenOf(user, 'refresh'),
        'user_id': '$user',
        'display_name': name,
      };

  void _wrote(Tab by) {
    for (final tab in _tabs) {
      if (tab != by) tab._others.add(null);
    }
  }
}

/// One tab's way to its browser's storage.
class Tab extends Mock implements FlutterSecureStorage {
  Tab._(this._browser) {
    when(
      () => read(key: any(named: 'key')),
    ).thenAnswer((i) async => _browser.saved[i.namedArguments[#key]]);
    when(
      () => write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((i) async {
      _browser.saved[i.namedArguments[#key] as String] =
          i.namedArguments[#value] as String;
      _browser._wrote(this);
    });
    when(() => delete(key: any(named: 'key'))).thenAnswer((i) async {
      _browser.saved.remove(i.namedArguments[#key]);
      _browser._wrote(this);
    });
  }

  final OneBrowser _browser;
  final _others = StreamController<void>.broadcast();

  late final tokens = TokenStorage(
    storage: this,
    otherTabWrites: _others.stream,
  );
}
