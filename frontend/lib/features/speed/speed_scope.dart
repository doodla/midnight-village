import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/api_client.dart';
import '../../core/api/auth_interceptor.dart';
import '../../core/api/authenticated_client.dart';
import '../../core/storage/tab_storage.dart';
import '../../core/storage/tab_storage_provider.dart';
import '../../core/update/build_id.dart';
import '../../core/wakelock/wakelock_service.dart';
import '../../core/websocket/open_socket.dart';
import '../../core/websocket/reopen_on_network_return.dart';
import '../../design_system/teach/learned_store.dart';
import '../auth/presentation/auth_notifier.dart';
import '../game/presentation/new_build_provider.dart';
import '../game/presentation/reader_start_provider.dart';
import '../game/presentation/table_screen.dart';
import 'recorded_table.dart';
import 'recording.dart';

/// Puts memory where the phone's own storage is, for as long as this page is
/// open, signed in as [recording]'s player. Before anything reads: the
/// phone's sign-in, seat, learned cues and settings are never touched. Each
/// call empties it, so every round starts as on a new phone.
Future<void> storeInMemory([Recording? recording]) async {
  // The plugins' own stand-ins: all this app stores goes through these two.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  // ignore: invalid_use_of_visible_for_testing_member
  FlutterSecureStorage.setMockInitialValues({
    if (recording != null) ...{
      'access_token': _token('access'),
      'refresh_token': _token('refresh'),
      'user_id': '${recording.playerId}',
      'display_name': recording.playerName,
    },
  });
  await restoreLearned();
  await restoreLocalSteps();
}

/// Reads as a sign-in that never ends, so it is never renewed. No server
/// would take it.
String _token(String kind) {
  String part(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'none'})}.'
      '${part({'token_type': kind, 'exp': 32503680000})}.none';
}

/// The real app over [table]: everything between it and a network, a server
/// or the phone's storage is replaced here, and nothing else.
List<Override> speedScope(RecordedTable table, WakelockService wakelock) {
  const api = '${RecordedTable.origin}/api';
  Dio dio() => Dio(BaseOptions(baseUrl: api))..httpClientAdapter = table;
  return [
    apiClientProvider.overrideWith((ref) => ApiClient(dio: dio())),
    authenticatedClientProvider.overrideWith(
      (ref) => AuthenticatedClient(
        baseUrl: api,
        interceptor: AuthInterceptor(
          tokenStorage: ref.watch(tokenStorageProvider),
          unauthenticatedClient: ref.watch(apiClientProvider),
          onAuthFailure: () {},
        ),
        dio: dio(),
      ),
    ),
    webSocketChannelsProvider.overrideWithValue(table.open),
    networkReturnsProvider.overrideWithValue(const Stream.empty()),
    tabStorageProvider.overrideWithValue(MemoryTabStorage()),
    wakelockServiceProvider.overrideWithValue(wakelock),
    buildIdProvider.overrideWithValue(BuildId.local),
    inBrowserProvider.overrideWithValue(false),
  ];
}
