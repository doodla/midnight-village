import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/asked_again.dart';

import 'helpers/contract/contract_shape.dart';
import 'helpers/finger.dart';
import 'helpers/mock_http_client.dart';
import 'helpers/quiet_field.dart';
import 'helpers/test_fonts.dart';

/// Global test configuration — loaded automatically by the Flutter test runner.
///
/// Responsibilities:
/// 1. Load the app's fonts so text and icons render as real glyphs.
/// 2. Check every body a test registers on [MockHttpClient] against what the
///    server sends (`contract_samples/`, see `helpers/contract/`).
/// 3. Fail a test that draws a picture that is missing or does not decode
///    (`ArtPicture.debugBeforeDraw`, `AskedAgain.debugOnError`).
/// 4. Fail a test that presses a main button with no frame between the
///    finger going down and up (`installFingerRule`, helpers/finger.dart).
/// 5. Resolve golden paths against `test/design_system/`, so every golden
///    test shares one baseline set in `test/design_system/goldens/`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Without it the app is the live one, and tests fail that have nothing wrong.
  if (!const bool.hasEnvironment('ENV')) {
    throw StateError('Run it as `flutter test --dart-define=ENV=dev <file>`.');
  }
  TestWidgetsFlutterBinding.ensureInitialized();
  await loadAppFonts();

  MockHttpClient.responseCheck = checkHttpBody;

  // A role portrait (or any picture) that is not a file of the app fails every
  // test that draws it, the moment it is built; bytes that do not decode fail
  // it too. A test that feeds bad bytes on purpose clears `debugOnError`.
  ArtPicture.debugBeforeDraw = (image) {
    if (!File(image.path).existsSync()) {
      throw StateError('Picture is not a file in the app: ${image.path}');
    }
  };
  AskedAgain.debugOnError = (path, error) {
    throw StateError('Picture $path did not load: $error');
  };

  installFingerRule();

  // The screens as the web draws them: with the sound's switch.
  Sounds.available = true;

  // `--dart-define=FIELD_QUIET=true`: every test with the live app's quiet
  // field recorder and its beacon on (what every live phone runs), to show
  // it changes nothing a test can see (`quietFieldInTests`).
  quietFieldInTests();

  goldenFileComparator = LocalFileComparator(
    Uri.file('${Directory.current.path}/test/design_system/placeholder.dart'),
  );

  await testMain();
}
