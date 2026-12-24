import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/pending.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'text_scale.dart';

/// The end board on the results [results], for the player in seat [viewer]
/// (0 is the first), as a host or a guest, at text size [scale]. A guest's
/// host is the first seat. With [reveal] the board plays its reveal from the
/// first frame (the clock at 0 after this returns). [hostName] in place of
/// the first seat's; with [hostLeft] a guest has no host to name;
/// [newGame]: the host has played again. The marks are the results' own
/// ([GameOutcome.marks]) unless [marks] says otherwise.
Future<void> pumpEndBoardOn(
  WidgetTester tester,
  Map<String, dynamic> results, {
  int viewer = 0,
  bool host = true,
  double scale = 1,
  ScrollController? controller,
  bool reveal = false,
  bool reduceMotion = false,
  VoidCallback? onPlayAgain,
  VoidCallback? onLeave,
  EndMarks? marks,
  VoidCallback? onMark,
  bool stepTaught = false,
  VoidCallback? onStepTaught,
  EndAct? busy,
  RequestFailure? failure,
  bool hostLeft = false,
  String? hostName,
  bool newGame = false,
}) async {
  final outcome = GameOutcome.fromJson(results);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: skinTheme(SkinId.fallback.skin),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: ambientTextScaler(context, scale),
          disableAnimations: reduceMotion,
        ),
        child: app!,
      ),
      // As the app shows it: this phone's settings lie over it.
      home: ProviderScope(
        child: SettingsLayer(
          atTable: true,
          child: EndBoardView(
            outcome: outcome,
            viewerId: outcome.seats[viewer].id,
            isHost: host,
            hostName: host || hostLeft
                ? null
                : hostName ?? outcome.seats.first.name,
            newGame: newGame,
            onPlayAgain: onPlayAgain ?? () {},
            onLeave: onLeave ?? () {},
            marks: marks ?? outcome.marks,
            onMark: onMark,
            scrollController: controller,
            reveal: reveal,
            stepTaught: stepTaught,
            onStepTaught: onStepTaught,
            busy: busy,
            failure: failure,
            onTryAgain: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}
