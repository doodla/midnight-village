import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/healing/healing.dart';
import '../../core/update/stale_smell.dart';

/// A picture that did not come (a lost request, a Wi-Fi sign-in page answered
/// for it) is asked for again, with the backoff of every other fetch, for as
/// long as it is on screen. Flutter's [Image] asks once and stays empty until
/// it is given another picture. Nothing is drawn meanwhile.
///
/// [builder] hands both of its arguments to the [Image] it makes.
class AskedAgain extends StatefulWidget {
  const AskedAgain(this.path, {super.key, required this.builder});

  /// The picture's file.
  final String path;
  final Widget Function(Key key, ImageErrorWidgetBuilder lost) builder;

  /// Test hook (`test/flutter_test_config.dart`); null in the app. Quietly
  /// drawing nothing is right for a player on a bad line, but it let a missing
  /// Werewolf portrait ship with every test green: under test a picture that
  /// does not load fails the test that shows it.
  @visibleForTesting
  static void Function(String path, Object error)? debugOnError;

  @override
  State<AskedAgain> createState() => _AskedAgainState();
}

class _AskedAgainState extends State<AskedAgain> {
  var _asked = 0;
  Timer? _again;

  Widget _lost(BuildContext context, Object error, StackTrace? stack) {
    if (_again == null) {
      // What came may not be a picture: the bundle must not keep it.
      DefaultAssetBundle.of(context).evict(widget.path);
      // A page where a picture should be: the build may be out of date.
      StaleSmell.report();
      AskedAgain.debugOnError?.call(widget.path, error);
      _again = Timer(const HealTiming().retryAfter(_asked), () {
        _again = null;
        setState(() => _asked++);
      });
    }
    return const SizedBox.expand();
  }

  @override
  void didUpdateWidget(AskedAgain old) {
    super.didUpdateWidget(old);
    if (widget.path == old.path) return;
    // Another picture: it does not wait for the lost one's turn.
    _again?.cancel();
    _again = null;
    _asked = 0;
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(ValueKey(_asked), _lost);
}
