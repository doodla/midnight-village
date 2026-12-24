import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/skin_choice.dart';

/// The app around one made scene: its look and its art, none of its screens.
class SceneFrame extends ConsumerWidget {
  const SceneFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultAssetBundle(
    bundle: appAssets,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ref.watch(appThemeProvider),
      home: GroundScope(ground: GroundKind.night, child: child),
    ),
  );
}

/// One of the app's cards moves on a plain ground and nothing else does: the
/// least this engine can draw. Late here too, the engine or where it draws is
/// slow on this phone; smooth here, the app's full screens are what is heavy.
class CardScene extends StatefulWidget {
  const CardScene({super.key, required this.said});

  /// Hears `card` as it starts to move and `done` once it has stood still.
  final void Function(String step) said;

  @override
  State<CardScene> createState() => _CardSceneState();
}

class _CardSceneState extends State<CardScene>
    with SingleTickerProviderStateMixin {
  static const _settles = Duration(seconds: 2);
  static const _told = Duration(seconds: 1);
  static const _rounds = 4;
  static const _width = 180.0;
  static const _reach = 70.0;
  static const _tilt = 0.12;

  late final _moves = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_play()));
  }

  Future<void> _play() async {
    await Future<void>.delayed(_settles);
    if (!mounted) return;
    widget.said('card');
    await _moves.forward();
    await Future<void>.delayed(_told);
    widget.said('done');
  }

  @override
  void dispose() {
    _moves.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.skin.ground(GroundKind.night).ground,
    child: Center(
      child: AnimatedBuilder(
        animation: _moves,
        builder: (context, card) {
          final swing = math.sin(_moves.value * _rounds * 2 * math.pi);
          return Transform.translate(
            offset: Offset(swing * _reach, 0),
            child: Transform.rotate(angle: swing * _tilt, child: card),
          );
        },
        child: const RepaintBoundary(
          child: SizedBox(
            width: _width,
            child: AspectRatio(
              aspectRatio: RoleCard.gridCellAspect,
              child: RoleCard(role: RoleId.robber),
            ),
          ),
        ),
      ),
    ),
  );
}
