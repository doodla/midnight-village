import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/waiting_sign.dart';

/// What the phone tells the player as [words]: a line that shows them, or,
/// for what is lost (a tap not sent, the server out of reach), the sign that
/// speaks them while the lantern is out ([LostSign], a failing [Waiting]).
Finder said(String words) => find.byWidgetPredicate(
  (w) => switch (w) {
    Text(:final data) => data == words,
    LostSign(:final spoken) => spoken == words,
    Waiting(failing: true) => words == BannerCopy.offline,
    _ => false,
  },
  description: 'said "$words"',
);
