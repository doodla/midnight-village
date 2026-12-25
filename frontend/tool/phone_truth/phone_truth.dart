// The app players get, in a page with no server: its screens, art, controllers
// and motion, with the HTTP adapter, the sockets and the saved sign-in replaced
// by one made-up game (scripted_server.dart). Built by build.sh; nothing in lib/
// imports it. It follows lib/main.dart line by line but for the address bar,
// which this page must leave alone.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/core/api/api_client.dart';
import 'package:midnight_village/core/api/ask_again_on_return.dart';
import 'package:midnight_village/core/api/auth_interceptor.dart';
import 'package:midnight_village/core/api/authenticated_client.dart';
import 'package:midnight_village/core/config/env.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/core/storage/token_storage.dart';
import 'package:midnight_village/core/storage/user_storage.dart';
import 'package:midnight_village/core/websocket/open_socket.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/perf/field_start.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/system_bars.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/design_system/skin_loader.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/last_seat.dart';
import 'package:midnight_village/main.dart' show registerFontLicences;

import 'card_scene.dart';
import 'scripted_server.dart';
import 'slide_scene.dart';

@JS('truthGame')
external String get _recorded;

@JS('truthSaid')
external void _said(String step);

/// Set before the start: this one [SlideScene] plays in place of the game.
@JS('truthScene')
external String? get _scene;

@JS('truthFrames')
external set _frames(String each);

/// The page calls it once the game's own numbers are taken: [CardScene] plays.
@JS('truthCard')
external set _playCard(JSFunction play);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ScriptedServer.refuseReal(Uri.parse(Env.apiUrl));
  setUrlStrategy(null);
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    systemBarsOver(SkinId.fallback.skin.ground(GroundKind.night)),
  );
  registerFontLicences();
  startPerfField();
  await restoreLearned();
  await restoreLocalSteps();
  final game = jsonDecode(_recorded) as Json;
  if (_scene case final scene?) {
    await SkinLoader().prepare(SkinId.fallback.skin);
    runApp(
      ProviderScope(
        child: SlideScene(
          scene,
          game,
          said: (step, [frames = const []]) {
            _frames = jsonEncode(frames);
            _said(step);
          },
        ),
      ),
    );
    return;
  }
  _playCard = (() {
    runApp(
      ProviderScope(
        child: SceneFrame(child: CardScene(said: (step) => _said(step))),
      ),
    );
  }).toJS;
  final server = ScriptedServer(game, said: (step) => _said(step));
  Dio dio() => Dio(
    BaseOptions(
      baseUrl: Env.apiUrl,
      headers: {'Content-Type': 'application/json'},
    ),
  )..httpClientAdapter = server;
  final storage = _SignedIn(server.userId, server.name);
  runApp(
    ProviderScope(
      overrides: [
        tokenStorageProvider.overrideWith((ref) {
          final tokens = TokenStorage(storage: storage);
          ref.onDispose(tokens.dispose);
          return tokens;
        }),
        userStorageProvider.overrideWithValue(UserStorage(storage: storage)),
        apiClientProvider.overrideWithValue(ApiClient(dio: dio())),
        authenticatedClientProvider.overrideWith(
          (ref) => askAgainOnReturn(
            ref,
            AuthenticatedClient(
              baseUrl: Env.apiUrl,
              interceptor: AuthInterceptor(
                tokenStorage: ref.watch(tokenStorageProvider),
                unauthenticatedClient: ref.watch(apiClientProvider),
                onAuthFailure: () => ref.invalidate(authProvider),
                retryFetch: (options) => dio().fetch<dynamic>(options),
              ),
              now: ref.watch(clockProvider),
              dio: dio(),
            ),
          ),
        ),
        webSocketChannelsProvider.overrideWithValue(server.open),
      ],
      child: const App(),
    ),
  );
  unawaited(
    SkinLoader()
        .prepare(
          SkinId.fallback.skin,
          back: CardBack.forGame(LastSeat.openingGame),
          wolf: WerewolfPortrait.forGame(LastSeat.openingGame),
        )
        .whenComplete(Sounds.start),
  );
}

/// A phone already signed in, its account in memory only.
class _SignedIn implements FlutterSecureStorage {
  _SignedIn(int id, String name)
    : _kept = {
        'access_token': _token(id),
        'refresh_token': _token(id),
        'user_id': '$id',
        'display_name': name,
      };

  final Map<String, String?> _kept;

  static String _token(int id) {
    final day = DateTime.now().add(const Duration(days: 1));
    final claims = jsonEncode({
      'user_id': id,
      'exp': day.millisecondsSinceEpoch ~/ 1000,
    });
    return 'made.${base64Url.encode(utf8.encode(claims))}.up';
  }

  @override
  Object? noSuchMethod(Invocation call) {
    final key = call.namedArguments[#key] as String?;
    switch (call.memberName) {
      case #read:
        return Future<String?>.value(_kept[key]);
      case #write:
        _kept[key!] = call.namedArguments[#value] as String?;
        return Future<void>.value();
      case #delete:
        _kept.remove(key);
        return Future<void>.value();
      default:
        return super.noSuchMethod(call);
    }
  }
}
