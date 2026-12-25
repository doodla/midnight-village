import 'package:flutter/widgets.dart';
import 'package:midnight_village/design_system/feel/ambient.dart';

/// [e] is what the player has before them: not under an open sheet, nor on a
/// page laid to rest under the paper of a table that sleeps.
bool inFront(Element e) =>
    (ModalRoute.of(e)?.isCurrent ?? true) &&
    !(e.findAncestorWidgetOfExactType<AmbientRest>()?.resting ?? false);
