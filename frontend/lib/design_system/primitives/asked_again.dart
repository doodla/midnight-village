import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/healing/healing.dart';
import '../../core/update/stale_smell.dart';
import '../load_once_bundle.dart';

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
  /// This picture's asking; another picture gets its own.
  var _asking = AskingAgain();

  /// Which [Image] this is: a new one asks, one that stays keeps the last
  /// picture up until the next is there.
  var _image = 0;

  Widget _lost(BuildContext context, Object error, StackTrace? stack) {
    _asking.lost(
      widget.path,
      error,
      () => setState(() => _image++),
      DefaultAssetBundle.of(context),
    );
    return const SizedBox.expand();
  }

  @override
  void didUpdateWidget(AskedAgain old) {
    super.didUpdateWidget(old);
    if (widget.path == old.path) return;
    final lost = _asking.waiting;
    _asking.stop();
    _asking = AskingAgain();
    // Nothing is up: another picture does not wait for the lost one's turn,
    // and a new [Image] does not take the old one's loss for its own.
    if (lost) _image++;
  }

  @override
  void dispose() {
    _asking.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(ValueKey(_image), _lost);
}

/// When one lost picture is asked for again, for whoever reads it: [AskedAgain]
/// for an [Image], the painted board for the pictures it paints itself.
class AskingAgain {
  var _asked = 0;
  VoidCallback? _cancel;

  /// The file at [path] did not come: [again] is called when it is time. Told
  /// a second time before that, nothing changes.
  void lost(String path, Object error, VoidCallback again, AssetBundle bundle) {
    if (_cancel != null) return;
    // A page where a picture should be: the build may be out of date.
    StaleSmell.report();
    AskedAgain.debugOnError?.call(path, error);
    void retry() {
      _cancel = null;
      _asked++;
      again();
    }

    if (bundle is LoadOnceBundle) _cancel = bundle.whenWarm(path, retry);
    _cancel ??= Timer(const HealTiming().retryAfter(_asked), retry).cancel;
  }

  /// It was lost and its next asking is still to come.
  bool get waiting => _cancel != null;

  void stop() {
    _cancel?.call();
    _cancel = null;
  }
}
