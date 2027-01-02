import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/host/app_binding.dart';
import 'package:midnight_village/features/settings/phone_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Flutter's own animations ask the phone, not the page: the player's choice
// must reach them too, both ways.

/// Whether a one second animation is still under way after a tenth of it.
Future<bool> _moves(WidgetTester tester) async {
  final run = AnimationController(
    vsync: tester,
    duration: const Duration(seconds: 1),
  )..forward();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  final moving = run.isAnimating;
  run.dispose();
  return moving;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets("an animation follows the phone's setting until the player "
      'chooses, and then the choice, both ways', (tester) async {
    final phone = tester.platformDispatcher;
    void asksForLess({required bool less}) =>
        phone.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
          disableAnimations: less,
        );
    addTearDown(phone.clearAccessibilityFeaturesTestValue);
    addTearDown(() => ChosenMovement.less = null);
    final app = ProviderContainer();
    addTearDown(app.dispose);
    final settings = app.read(phoneSettingsProvider.notifier);

    expect(await _moves(tester), isTrue);
    asksForLess(less: true);
    expect(await _moves(tester), isFalse);

    await settings.setLessMovement(on: false);
    expect(await _moves(tester), isTrue, reason: 'chosen off, the phone on');

    asksForLess(less: false);
    await settings.setLessMovement(on: true);
    expect(await _moves(tester), isFalse, reason: 'chosen on, the phone off');
  });
}
