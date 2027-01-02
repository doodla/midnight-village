import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../design_system/copy/copy.dart';
import '../../design_system/layout/space.dart';
import '../../design_system/load_once_bundle.dart';
import '../../design_system/primitives/fit_line.dart';
import '../../design_system/primitives/panels.dart';
import '../../design_system/primitives/primary_button.dart';
import '../../design_system/primitives/screen_frame.dart';
import '../../design_system/primitives/secondary_button.dart';
import '../../design_system/skin/dress.dart';
import '../../design_system/skin/ground.dart';
import '../../design_system/skin/ground_scope.dart';
import '../../design_system/skin/skin.dart';
import '../../design_system/skin/skin_choice.dart';
import 'speed_result.dart';
import 'speed_run.dart';
import 'speed_scope.dart';
import 'speed_script.dart';
import 'trial_pages.dart';

/// The page at `/speed`: its two pages, and between them the real app.
class SpeedApp extends StatelessWidget {
  const SpeedApp({super.key, required this.run});

  final SpeedRun run;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: run,
    builder: (context, state, _) => switch (state) {
      SpeedPlaying(:final table) => ProviderScope(
        key: ObjectKey(table),
        overrides: speedScope(table, run.wakelock),
        child: const App(),
      ),
      _ => ProviderScope(
        key: const ValueKey('pages'),
        child: Consumer(
          // No MaterialApp: with a `home` it brings code the app has no other
          // use for, and every player downloads what is compiled in.
          builder: (context, ref, _) => DefaultAssetBundle(
            bundle: appAssets,
            child: Theme(
              data: ref.watch(appThemeProvider),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: GroundScope(
                  ground: GroundKind.night,
                  child: switch (run.trial) {
                    null => SpeedPage(state: state, onStart: run.start),
                    final trial => TrialPages(trial: trial, run: run),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    },
  );
}

/// The start, or why the last run has no result, or its result. The words stand
/// on a panel of their own: the village's moon is as light as they are.
class SpeedPage extends StatefulWidget {
  const SpeedPage({super.key, required this.state, required this.onStart});

  final SpeedState state;
  final VoidCallback onStart;

  @override
  State<SpeedPage> createState() => _SpeedPageState();
}

class _SpeedPageState extends State<SpeedPage> {
  var _copied = false;

  Future<void> _copy(SpeedResult result) async {
    await Clipboard.setData(ClipboardData(text: jsonEncode(result.toJson())));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final state = widget.state;
    final result = state is SpeedDone ? state.result : null;
    final halt = state is SpeedBroken ? state.halt : result?.stopped;
    return ScreenFrame(
      dress: Dress.paper,
      ground: GroundKind.night,
      body: OutlinePanel(
        child: DefaultTextStyle.merge(
          style: type.body,
          textAlign: TextAlign.center,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: Space.md,
            children: [
              Semantics(
                header: true,
                child: FitWords(
                  halt?.words ??
                      switch (result?.smooth) {
                        final n? => SpeedCopy.smooth.fill({'n': n}),
                        _ when result == null => SpeedCopy.title,
                        _ when result.reducedMotion => SpeedCopy.animationsOff,
                        _ => SpeedCopy.notEvery,
                      },
                  textAlign: TextAlign.center,
                  style: type.headline,
                ),
              ),
              if (halt?.moment case final moment?)
                Text(SpeedCopy.stoppedAt.fill({'moment': moment.words})),
              if (result == null)
                Text(SpeedCopy.lede, style: type.lede)
              else
                ..._told(result, type.title),
            ],
          ),
        ),
      ),
      actions: [
        if (result == null)
          PrimaryButton(
            label: SpeedCopy.start,
            size: ButtonSize.large,
            onPressed: widget.onStart,
          )
        else ...[
          PrimaryButton(
            label: _copied ? BannerCopy.copied : SpeedCopy.copyResult,
            onPressed: () => unawaited(_copy(result)),
          ),
          SecondaryButton(label: SpeedCopy.again, onPressed: widget.onStart),
        ],
      ],
    );
  }

  static List<Widget> _told(SpeedResult result, TextStyle title) {
    final rounds = result.rounds;
    final scored = !result.reducedMotion;
    return [
      Text(SpeedCopy.test.fill({'n': SpeedResult.version})),
      if (result.firstFour case final n?)
        Text(SpeedCopy.firstFour.fill({'n': n}), style: title),
      if (result.stopped?.words != SpeedCopy.touched &&
          rounds.any((round) => round.touched.contains(true)))
        const Text(SpeedCopy.touched),
      if (result.worst case final worst?)
        Text(
          SpeedCopy.worst.fill({
            'moment': worst.moment.words,
            'n': SpeedResult.share(worst.stats)!,
            'seconds': SpeedResult.seconds(worst.stats.worst),
          }),
        ),
      Text(
        '${switch (result.run) {
          1 => switch (result.gameKept) {
            true => SpeedCopy.gameKept,
            false => SpeedCopy.gameNew,
            null => SpeedCopy.firstRun,
          },
          final n => SpeedCopy.notFirst.fill({'n': n}),
        }}\n'
        '${SpeedCopy.pictures.fill({'n': rounds.first.picturesReady})}',
      ),
      if (scored) ...[
        Column(
          children: [
            _row('', SpeedCopy.first, SpeedCopy.second),
            for (final moment in Moment.values)
              _row(
                moment.words,
                _cell(rounds.first, moment),
                _cell(rounds.last, moment),
              ),
          ],
        ),
        Text(
          '${SpeedCopy.tooClose.fill({'n': SpeedResult.tooClose})}\n'
          '${SpeedCopy.momentTooClose.fill({'n': SpeedResult.momentTooClose})}',
        ),
      ],
    ];
  }

  static Widget _row(String moment, String first, String second) => Row(
    children: [
      for (final words in [moment, first, second]) Expanded(child: Text(words)),
    ],
  );

  static String _cell(SpeedRound round, Moment moment) =>
      switch (round.moments[moment]) {
        final stats? when SpeedResult.share(stats) != null =>
          '${SpeedResult.share(stats)} · ${SpeedResult.seconds(stats.worst)} s',
        _ => SpeedCopy.notMeasured,
      };
}
