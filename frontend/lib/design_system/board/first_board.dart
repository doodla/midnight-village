import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../primitives/drawn.dart';
import '../primitives/fit_line.dart';
import '../primitives/nudge.dart';
import '../primitives/viewfinder.dart';
import '../skin/skin.dart';
import 'board_said.dart';
import 'board_stage.dart';
import 'board_type.dart';
import 'first_places.dart';
import 'lobby_paper.dart';

part 'first_papers.dart';

/// What the first page asks for under the name.
enum FirstStep {
  /// The two ways to a table that is there: scan its code, or type it.
  ways,

  /// The code, being typed or whole.
  code,

  /// Nothing more: the table's link was opened.
  link,
}

/// The first page on the painted board: the board before anybody has hung up a
/// name. The game's title stands in the sky, the name's paper hangs under the
/// lantern, and under it are the ways to a table.
///
/// A name that is there is amber, as the player's own name is on every board;
/// while it is typed its paper is bone. With the keyboard up the papers go up by
/// what it covers, and the [join] button with them, right under what it joins
/// with; without it every button stands in the [foot].
class FirstBoard extends StatelessWidget {
  const FirstBoard({
    super.key,
    required this.step,
    required this.name,
    required this.nameFocus,
    required this.nameNudge,
    required this.nameLength,
    required this.nameFormatter,
    required this.onNameEntered,
    this.autofocusName = false,
    required this.code,
    required this.codeFocus,
    required this.codeLength,
    required this.codeFormatter,
    required this.onCodeEntered,
    this.autofocusCode = false,
    this.lastWon,
    this.online,
    this.notice,
    this.onScan,
    this.onType,
    this.join,
    required this.notes,
    required this.foot,
    this.onStill,
  });

  final FirstStep step;
  final TextEditingController name;
  final FocusNode nameFocus;
  final GlobalKey<NudgeState> nameNudge;
  final int nameLength;
  final TextInputFormatter nameFormatter;
  final VoidCallback onNameEntered;
  final bool autofocusName;

  final TextEditingController code;
  final FocusNode codeFocus;
  final int codeLength;
  final TextInputFormatter codeFormatter;
  final VoidCallback onCodeEntered;
  final bool autofocusCode;

  /// How this player's last game went; null: nothing is said.
  final bool? lastWon;

  /// Players at tables now; null while unknown.
  final int? online;

  final BoardSaid? notice;

  /// Null: this phone cannot scan, and typing the code is the one way.
  final VoidCallback? onScan;
  final VoidCallback? onType;

  /// "Join", once there is a code to join with, over the keyboard.
  final Widget? join;

  /// That notes are kept: along the board's foot at every step.
  final Widget notes;
  final Widget foot;
  final VoidCallback? onStill;

  @override
  Widget build(BuildContext context) =>
      // A field to type on needs one.
      Material(
        type: MaterialType.transparency,
        child: BoardStage(foot: foot, onStill: onStill, layer: _layer),
      );

  Widget _layer(BuildContext context, Size size, double foot) {
    final won = step == FirstStep.ways ? lastWon : null;
    final covered = MediaQuery.viewInsetsOf(context).bottom;
    // Beside the lamp, unless the papers have gone up over it.
    final all = this.notice;
    final lamp = covered == 0 && all != null && all.beside ? all : null;
    final notice = lamp == null ? all : null;
    final places = FirstPlaces(
      size: size,
      foot: foot,
      textScale: MediaQuery.textScalerOf(context).scale(1),
      told: won != null,
      notice: notice != null,
    );
    // Under the name, or under the code that was refused.
    final said = step == FirstStep.code
        ? places.under.shift(Offset(0, places.codeHeight + places.gap))
        : places.under;
    final joinAt = notice != null
        ? said.bottom + places.gap
        : step == FirstStep.code
        ? places.code.bottom + places.gap
        : places.name.bottom + places.gap;
    final lowest = join != null
        ? joinAt + _joinHeight
        : notice != null
        ? said.bottom
        : step == FirstStep.code
        ? places.code.bottom
        : places.name.bottom;
    final up = covered == 0
        ? 0.0
        : math.max(0, lowest + Space.sm - (size.height - covered)).toDouble();
    final title = places.title(MediaQuery.paddingOf(context).top);
    return Stack(
      children: [
        Positioned.fromRect(
          rect: title,
          child: Semantics(
            header: true,
            // Papers that have gone up over it: gone, not half covered.
            child: Opacity(
              opacity: places.name.top - up < title.bottom ? 0 : 1,
              child: MediaQuery.withNoTextScaling(
                child: FitLine(
                  JoinCopy.title,
                  style: context.skin.typography.heroTitle.sized(
                    places.big ? 46 : (places.low ? 33 : 36),
                    color: context.ground.text,
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: places.notes,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: places.text,
            child: Center(child: notes),
          ),
        ),
        AnimatedPositioned(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : Motion.quick,
          curve: Curves.easeOut,
          left: 0,
          top: -up,
          width: size.width,
          height: size.height,
          child: Stack(
            children: [
              Positioned.fromRect(
                rect: places.name,
                child: Nudge(
                  key: nameNudge,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _NamePaper(
                        board: this,
                        places: places,
                        won: places.told ? won : null,
                      ),
                      const Nails(wide: true),
                    ],
                  ),
                ),
              ),
              if (step == FirstStep.ways) ...[
                if (onScan != null)
                  Positioned.fromRect(
                    rect: places.scan,
                    child: _Way(
                      paper: LobbyPaper.bone,
                      label: ScanCopy.scan,
                      onTap: onScan,
                      places: places,
                      picture: const _CameraPicture(),
                    ),
                  ),
                Positioned.fromRect(
                  rect: onScan != null
                      ? places.type
                      : places.scan.expandToInclude(places.type),
                  child: _Way(
                    paper: LobbyPaper.navy,
                    label: ScanCopy.typeCode,
                    onTap: onType,
                    places: places,
                    picture: null,
                    cells: codeLength,
                  ),
                ),
                if (onScan != null)
                  Positioned.fromRect(rect: places.scan, child: const Nails()),
                if (onScan != null)
                  Positioned.fromRect(rect: places.type, child: const Nails()),
                if (online case final online? when places.hasRow)
                  Positioned(
                    left: places.left,
                    right: size.width - places.right,
                    top: places.scan.bottom,
                    bottom: size.height - places.bottom,
                    child: Center(
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: places.text,
                        child: FitLine(
                          JoinCopy.online.fill({'n': online}),
                          style: context.skin.typography.bodyStrong.copyWith(
                            color: context.ground.text,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              if (step == FirstStep.code)
                Positioned.fromRect(
                  rect: places.code,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _CodePaper(board: this, places: places),
                      const Nails(wide: true),
                    ],
                  ),
                ),
              if (notice != null)
                Positioned.fromRect(
                  rect: said,
                  child: Center(child: notice),
                ),
              ?lamp?.over(
                left: places.left,
                right: places.right,
                papers: places.name.top,
                screen: size.width,
                text: places.text,
                big: places.big,
              ),
              if (join case final join?)
                Positioned(
                  left: places.left,
                  right: size.width - places.right,
                  top: joinAt,
                  child: join,
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// `PrimaryButton`'s, large, with room for the paper under it.
  static const _joinHeight = 64.0;
}
