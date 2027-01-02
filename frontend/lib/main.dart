import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app.dart';
import 'core/host/app_binding.dart';
import 'core/perf/breakage.dart';
import 'core/perf/on_glass.dart';
import 'core/perf/vercel_insights.dart';
import 'core/storage/refused_storage.dart';
import 'core/update/page_stub.dart'
    if (dart.library.js_interop) 'core/update/page_web.dart';
import 'core/web/name_page_stub.dart'
    if (dart.library.js_interop) 'core/web/name_page_web.dart';
import 'core/web/start_done_stub.dart'
    if (dart.library.js_interop) 'core/web/start_done_web.dart';
import 'design_system/art_memory.dart';
import 'design_system/feel/sounds.dart';
import 'design_system/perf/field_start.dart';
import 'design_system/primitives/broken_part.dart';
import 'design_system/skin/card_back.dart';
import 'design_system/skin/ground.dart';
import 'design_system/skin/skin_id.dart';
import 'design_system/skin/system_bars.dart';
import 'design_system/skin/werewolf_portrait.dart';
import 'design_system/skin_loader.dart';
import 'design_system/teach/learned_store.dart';
import 'features/game/presentation/table_screen.dart';
import 'features/lobby/presentation/last_seat.dart';
import 'features/settings/phone_settings.dart';
import 'features/speed/speed_main.dart';

Future<void> main() async => hearBreakage(_start);

Future<void> _start() async {
  AppBinding.ensureInitialized();
  WidgetsBinding.instance.addObserver(ArtMemory());
  if (opensSpeedRun(Uri.base)) {
    return speedMain(Uri.base, SkinId.fallback.skin);
  }
  // A table's link is `<origin>/join/<code>`, with no `#` (nothing changes on
  // other platforms). The web host serves the app for it (`vercel.json`).
  usePathUrlStrategy();
  // The screens run under the status and navigation bars, as the launch
  // screen does (android/app/src/main/res/values/styles.xml); each screen
  // sets the bars' icons for its ground (`systemBarsOver`).
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  SystemChrome.setSystemUIOverlayStyle(
    systemBarsOver(SkinId.fallback.skin.ground(GroundKind.night)),
  );
  registerFontLicences();
  mindRefusedStorage();
  drawBrokenParts(startOver);
  // The field recorder: quiet on the live app (a summary per game to the
  // server); off in a local run and the tests.
  startPerfField();
  // The cues this device has learned, before the first frame, so it is right.
  await restoreLearned();
  // What this phone is set to (vibration, less movement), as early.
  await restorePhoneSettings();
  // Whether this phone had gone on from the count, so a restart lands there.
  await restoreLocalSteps();
  runApp(const ProviderScope(child: App()));
  if (kIsWeb) {
    unawaited(
      waitForWebRaster(
        WidgetsBinding.instance.waitUntilFirstFrameRasterized,
      ).then((_) => webFirstPicture()),
    );
  }
  // 01's picture first, then the art secrets show, decoded long before the
  // first card is dealt. The card back of the game this device was last in
  // is decoded with them, so a restart in a game has it before the table is
  // even named. Then, on the web, the page may install what serves the next
  // visits from the cache.
  unawaited(
    SkinLoader()
        .prepare(
          SkinId.fallback.skin,
          // Leave the first Flutter picture alone on Skwasm. A browser
          // name field can stay open with no Flutter picture beneath it.
          opening: kIsWasm && openNamePage() == null
              ? WidgetsBinding.instance.waitUntilFirstFrameRasterized
              : null,
          back: CardBack.forGame(LastSeat.openingGame),
          wolf: WerewolfPortrait.forGame(LastSeat.openingGame),
        )
        .whenComplete(webStartDone)
        // Vercel's Speed Insights and Web Analytics, after the start (the live
        // app only).
        .whenComplete(startVercelInsights)
        .whenComplete(Sounds.start),
  );
}

/// The app from its beginning, at the player's seat (`/me/table/`): the page
/// again on the web, elsewhere everything it held let go of. So too in a
/// browser that keeps nothing ([storageRefused]): the page again would lose
/// the sign-in, and the seat with it.
@visibleForTesting
void startOver({
  bool onWeb = kIsWeb,
  Future<void> Function() reload = reloadPage,
}) => onWeb && !storageRefused
    ? unawaited(reload())
    : runApp(ProviderScope(key: UniqueKey(), child: const App()));

/// The bundled fonts and their OFL licence texts (assets/fonts/).
const _fontLicences = [
  ('Gloock', 'assets/fonts/gloock/OFL.txt'),
  ('Figtree', 'assets/fonts/figtree/OFL.txt'),
];

/// Lists the bundled fonts' licences on the app's licences page, as the SIL
/// Open Font License requires when the fonts ship with the app.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final (family, asset) in _fontLicences) {
      yield LicenseEntryWithLineBreaks([
        family,
      ], await rootBundle.loadString(asset));
    }
  });
}
