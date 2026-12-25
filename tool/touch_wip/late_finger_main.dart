import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';

void main() => runApp(const _Page());

class _Page extends StatefulWidget {
  const _Page();
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  var stage = 'night';
  void _go() {
    setState(() => stage = 'talk');
    SchedulerBinding.instance.addPostFrameCallback((_) {
      // ignore: avoid_print
      print('CHANGED');
      Timer(const Duration(milliseconds: 250), () {
        final busy = Stopwatch()..start();
        while (busy.elapsedMilliseconds < 500) {}
        // ignore: avoid_print
        print('FREE');
      });
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: skinTheme(SkinId.fallback.skin),
    builder: (context, app) =>
        GroundScope(ground: GroundKind.night, child: app!),
    home: Material(
      child: SceneSwitcher<String>(
        stage: stage,
        changeBetween: (_, _) => TableChanges.dawn,
        byHand: (_, _) => false,
        child: Column(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _go,
                child: const SizedBox.expand(),
              ),
            ),
            ChangePart(
              name: ScreenPart.foot,
              child: SizedBox(
                width: 300,
                height: 80,
                child: PrimaryButton(
                  label: stage == 'night' ? 'Swap'.w : 'Ready'.w,
                  // ignore: avoid_print
                  onPressed: () => print('PRESSED $stage'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

extension on String {
  Words get w => Words.forTest(this);
}
