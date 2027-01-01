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
                  child: switch (state) {
                    SpeedDone(:final result) => SpeedResultPage(
                      result: result,
                      onAgain: () => unawaited(run.start()),
                    ),
                    SpeedBroken(:final halt) => SpeedStartPage(
                      broke: halt,
                      onStart: () => unawaited(run.start()),
                    ),
                    _ => SpeedStartPage(onStart: () => unawaited(run.start())),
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

/// One sentence and one button. [broke]: why the last run has no result.
class SpeedStartPage extends StatelessWidget {
  const SpeedStartPage({super.key, required this.onStart, this.broke});

  final VoidCallback onStart;
  final SpeedHalt? broke;

  @override
  Widget build(BuildContext context) => _Page(
    words: [
      _Headline(broke?.words ?? SpeedCopy.title),
      if (broke?.moment case final moment?)
        Text(
          SpeedCopy.stoppedAt.fill({'moment': moment.words}),
          textAlign: TextAlign.center,
          style: context.skin.typography.body,
        ),
      Text(
        SpeedCopy.lede,
        textAlign: TextAlign.center,
        style: context.skin.typography.lede,
      ),
    ],
    actions: [
      PrimaryButton(
        label: SpeedCopy.start,
        size: ButtonSize.large,
        onPressed: onStart,
      ),
    ],
  );
}

/// [words] on a panel of their own: the village's moon is as light as they are.
class _Page extends StatelessWidget {
  const _Page({required this.words, required this.actions});

  final List<Widget> words;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ScreenFrame(
    dress: Dress.paper,
    ground: GroundKind.night,
    body: OutlinePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.md,
        children: words,
      ),
    ),
    actions: actions,
  );
}

class _Headline extends StatelessWidget {
  const _Headline(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: FitWords(
      words,
      textAlign: TextAlign.center,
      style: context.skin.typography.headline,
    ),
  );
}

class SpeedResultPage extends StatefulWidget {
  const SpeedResultPage({
    super.key,
    required this.result,
    required this.onAgain,
  });

  final SpeedResult result;
  final VoidCallback onAgain;

  @override
  State<SpeedResultPage> createState() => _SpeedResultPageState();
}

class _SpeedResultPageState extends State<SpeedResultPage> {
  var _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: jsonEncode(widget.result.toJson())),
    );
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final result = widget.result;
    final scored = !result.reducedMotion;
    final worst = scored ? result.worst : null;
    final rounds = result.rounds;
    return _Page(
      words: [
        _Headline(switch (result.smooth) {
          final n? => SpeedCopy.smooth.fill({'n': n}),
          _ when result.reducedMotion => SpeedCopy.animationsOff,
          _ => SpeedCopy.notEvery,
        }),
        if (worst != null)
          Text(
            SpeedCopy.worst.fill({
              'moment': worst.moment.words,
              'n': SpeedResult.share(worst.stats)!,
              'seconds': SpeedResult.seconds(worst.stats.worst),
            }),
            textAlign: TextAlign.center,
            style: type.title,
          ),
        Text(
          '${SpeedCopy.covers}\n'
          '${switch (result.run) {
            1 => switch (result.gameKept) {
              true => SpeedCopy.gameKept,
              false => SpeedCopy.gameNew,
              null => SpeedCopy.firstRun,
            },
            final n => SpeedCopy.notFirst.fill({'n': n}),
          }}\n'
          '${SpeedCopy.pictures.fill({'n': rounds.first.picturesReady})}',
          textAlign: TextAlign.center,
          style: type.body,
        ),
        if (scored)
          DefaultTextStyle.merge(
            style: type.body,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
          ),
        if (scored)
          Text(
            SpeedCopy.tooClose.fill({'n': SpeedResult.tooClose}),
            textAlign: TextAlign.center,
            style: type.body,
          ),
      ],
      actions: [
        PrimaryButton(
          label: _copied ? BannerCopy.copied : SpeedCopy.copyResult,
          onPressed: () => unawaited(_copy()),
        ),
        SecondaryButton(label: SpeedCopy.again, onPressed: widget.onAgain),
      ],
    );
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
