import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/core/host/vibration.dart';
import 'package:midnight_village/core/router/app_router.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/haptics.dart';
import 'package:midnight_village/features/settings/phone_settings.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/finger.dart';

// What this phone is set to, kept on it: Vibration, decided at the one place
// that vibrates (`Haptics`), and Less movement, decided at the one place every
// movement asks (`MediaQuery.disableAnimations`, set again by the app).

Future<void> _launch() =>
    restorePhoneSettings(preferences: DevicePreferences());

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

/// The app itself on a page that says what every movement is told.
Future<ProviderContainer> _app(WidgetTester tester) async {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        // The day's dress: on the night's own ground nothing ever vibrates.
        builder: (_, _) => OpenDay(
          child: SettingsLayer(
            atTable: false,
            child: Builder(
              builder: (context) => Text(
                MediaQuery.disableAnimationsOf(context) ? 'still' : 'moving',
              ),
            ),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [appRouterProvider.overrideWithValue(router)],
      child: const App(),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(App)));
}

void _phoneAsksForLess(WidgetTester tester, {required bool less}) =>
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: less);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    forgetRestoredPhoneSettings();
  });

  test('a new phone vibrates and has chosen nothing about movement', () async {
    await _launch();
    final now = _container().read(phoneSettingsProvider);
    expect(now.vibration, isTrue);
    expect(now.lessMovement, isNull);
  });

  test('both choices are there when the app opens again, on and off', () async {
    for (final on in [true, false]) {
      final store = _container().read(phoneSettingsProvider.notifier);
      await store.setVibration(on: on);
      await store.setLessMovement(on: on);

      forgetRestoredPhoneSettings();
      await _launch();
      final now = _container().read(phoneSettingsProvider);
      expect(now.vibration, on);
      expect(now.lessMovement, on);
    }
  });

  test('storage that fails changes nothing and stops nothing', () async {
    await restorePhoneSettings(
      preferences: DevicePreferences(open: () => throw StateError('no store')),
    );
    expect(_container().read(phoneSettingsProvider), const PhoneSettings());
  });

  testWidgets("movement follows the phone's own setting until it is chosen "
      'here, and then the choice wins both ways', (tester) async {
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final app = await _app(tester);
    expect(find.text('moving'), findsOneWidget);

    _phoneAsksForLess(tester, less: true);
    await tester.pumpAndSettle();
    expect(find.text('still'), findsOneWidget);

    await app.read(phoneSettingsProvider.notifier).setLessMovement(on: false);
    await tester.pumpAndSettle();
    expect(find.text('moving'), findsOneWidget);

    _phoneAsksForLess(tester, less: false);
    await app.read(phoneSettingsProvider.notifier).setLessMovement(on: true);
    await tester.pumpAndSettle();
    expect(find.text('still'), findsOneWidget);
  });

  testWidgets('a tap on the row "Less movement" stills the app at once, and '
      'the next lets it move', (tester) async {
    await _app(tester);
    await pressLikeAFinger(tester, find.byType(SettingsOpener));
    await tester.pumpAndSettle();
    final row = find.text(SettingsCopy.lessMovement);
    await pressLikeAFinger(tester, row);
    await tester.pumpAndSettle();
    expect(find.text('still'), findsOneWidget);
    await pressLikeAFinger(tester, row);
    await tester.pumpAndSettle();
    expect(find.text('moving'), findsOneWidget);
  });

  testWidgets('nothing vibrates once Vibration is off, until it is on again', (
    tester,
  ) async {
    final buzzes = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') buzzes.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final app = await _app(tester);
    void buzz() => Haptics.thud(tester.element(find.text('moving')));

    buzz();
    expect(buzzes, hasLength(1));

    await app.read(phoneSettingsProvider.notifier).setVibration(on: false);
    buzz();
    expect(buzzes, hasLength(1));

    await app.read(phoneSettingsProvider.notifier).setVibration(on: true);
    buzz();
    expect(buzzes, hasLength(2));
  });

  testWidgets('a start with Vibration off never vibrates', (tester) async {
    SharedPreferences.setMockInitialValues({
      PhoneSettings.vibrationKey: PhoneSettings.offValue,
    });
    await _launch();
    await _app(tester);
    expect(Haptics.on, isFalse);
  });

  test('only a phone that can vibrate is asked about it', () {
    bool can({
      required bool web,
      required TargetPlatform on,
      bool page = true,
    }) => canVibrate(web: web, platform: on, browserVibrates: page);
    expect(can(web: false, on: TargetPlatform.android), isTrue);
    expect(can(web: false, on: TargetPlatform.iOS), isTrue);
    expect(can(web: true, on: TargetPlatform.android), isTrue);
    // A browser with no such call (Firefox, every iPhone's) or on a computer,
    // where the call is there and nothing moves.
    expect(can(web: true, on: TargetPlatform.android, page: false), isFalse);
    expect(can(web: true, on: TargetPlatform.iOS), isFalse);
    expect(can(web: true, on: TargetPlatform.linux), isFalse);
    expect(can(web: false, on: TargetPlatform.macOS), isFalse);
  });
}
