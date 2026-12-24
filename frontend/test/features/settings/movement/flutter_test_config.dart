import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/host/app_binding.dart';

/// The app's own reading of "less movement" (`ChosenMovement`) in the binding
/// these tests run on, as `main` sets it up on a phone.
class _Binding extends AutomatedTestWidgetsFlutterBinding with ChosenMovement {}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  _Binding();
  await testMain();
}
