import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'friend_house.dart';

/// Who is home at this table, one light a friend in seat order ([homes]): the
/// houses of the far street (`SkyStage`). Read as a stage is built, never
/// followed: a street does not change while it is on screen.
class VillageScope extends InheritedWidget {
  const VillageScope({super.key, required this.homes, required super.child});

  final List<HouseLight> homes;

  /// None where no table is known: a hill with no houses.
  static List<HouseLight> homesOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<VillageScope>()?.homes ?? const [];

  @override
  bool updateShouldNotify(VillageScope old) => !listEquals(homes, old.homes);
}
