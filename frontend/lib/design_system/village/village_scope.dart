import 'package:flutter/widgets.dart';

/// How many [friends] sit at this table: the houses of the far street
/// (`SkyStage`). Read as a stage is built, never followed: a street does not
/// change while it is on screen.
class VillageScope extends InheritedWidget {
  const VillageScope({super.key, required this.friends, required super.child});

  final int friends;

  /// None where no table is known: a hill with no houses.
  static int friendsOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<VillageScope>()?.friends ?? 0;

  @override
  bool updateShouldNotify(VillageScope old) => friends != old.friends;
}
