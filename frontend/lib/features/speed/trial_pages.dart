import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../design_system/copy/copy.dart';
import '../../design_system/layout/space.dart';
import '../../design_system/primitives/fit_line.dart';
import '../../design_system/primitives/panels.dart';
import '../../design_system/primitives/primary_button.dart';
import '../../design_system/primitives/screen_frame.dart';
import '../../design_system/primitives/secondary_button.dart';
import '../../design_system/skin/dress.dart';
import '../../design_system/skin/ground.dart';
import '../../design_system/skin/skin.dart';
import 'speed_result.dart';
import 'speed_run.dart';
import 'speed_script.dart';
import 'speed_trial.dart';

/// The trial's page: its start, which game is next, why it broke off, or what
/// its games measured.
class TrialPages extends StatefulWidget {
  const TrialPages({super.key, required this.trial, required this.run});

  final SpeedTrial trial;
  final SpeedRun run;

  @override
  State<TrialPages> createState() => _TrialPagesState();
}

class _TrialPagesState extends State<TrialPages> {
  var _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: jsonEncode(widget.trial.toJson())),
    );
    widget.trial.forget();
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final type = context.skin.typography;
    final trial = widget.trial;
    final halt = switch (widget.run.value) {
      SpeedBroken(:final halt) => halt,
      _ => null,
    };
    final done = halt == null && trial.over;
    final playing = halt == null && !done && trial.on;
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
                      (playing
                          ? SpeedCopy.game.fill({
                              'n': trial.place,
                              'all': SpeedTrial.count,
                            })
                          : !done
                          ? SpeedCopy.trialTitle
                          : trial.reducedMotion
                          ? SpeedCopy.animationsOff
                          : SpeedCopy.trialDone),
                  textAlign: TextAlign.center,
                  style: type.headline,
                ),
              ),
              if (halt?.moment case final moment?)
                Text(SpeedCopy.stoppedAt.fill({'moment': moment.words})),
              if (done)
                ..._told(trial)
              else if (!playing)
                Text(
                  SpeedCopy.trialLede.fill({'n': SpeedTrial.count}),
                  style: type.lede,
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (done) ...[
          PrimaryButton(
            label: _copied ? BannerCopy.copied : SpeedCopy.copyResult,
            onPressed: () => unawaited(_copy()),
          ),
          SecondaryButton(label: SpeedCopy.again, onPressed: widget.run.start),
        ] else if (!playing)
          PrimaryButton(
            label: SpeedCopy.start,
            size: ButtonSize.large,
            onPressed: widget.run.start,
          ),
      ],
    );
  }

  static const _shown = [Moment.deal, Moment.card, Moment.dawn];

  static List<Widget> _told(SpeedTrial trial) => [
    Text(
      SpeedCopy.trialTest.fill({
        'n': SpeedResult.version,
        'trial': SpeedTrial.version,
      }),
    ),
    if (trial.games.any((game) => game.json['touched'] == true))
      const Text(SpeedCopy.touched),
    Column(
      spacing: Space.sm,
      children: [
        _row(['', for (final moment in _shown) moment.words]),
        for (final (index, game) in trial.games.indexed)
          _row([
            SpeedCopy.kindOf.fill({
              'n': index + 1,
              'kind': game.changed ? SpeedCopy.changed : SpeedCopy.plain,
            }),
            for (final moment in _shown) _cell(game, moment),
          ]),
      ],
    ),
    const Text(SpeedCopy.readCells),
    for (final (index, game) in trial.games.indexed)
      if (game.pieces.toList()..sort() case final pieces when pieces.isNotEmpty)
        Text(
          SpeedCopy.pieces.fill({
            'n': index + 1,
            'longest': pieces.last.round(),
            'middle': pieces[pieces.length ~/ 2].round(),
          }),
        ),
  ];

  static Widget _row(List<String> cells) =>
      Row(children: [for (final words in cells) Expanded(child: Text(words))]);

  static String _cell(TrialGame game, Moment moment) =>
      switch (game.of(moment, 'pictures')) {
        final pictures? when pictures > 0 => SpeedCopy.late.fill({
          'ms': game.of(moment, 'longest_gap_ms')!,
          'late': game.of(moment, 'late')!,
          'pictures': pictures,
        }),
        _ => SpeedCopy.notMeasured,
      };
}
