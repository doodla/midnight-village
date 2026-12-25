import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../feel/press.dart';
import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/art_picture.dart';
import '../primitives/fit_line.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'board_sign.dart';
import 'lobby_paper.dart';

/// Tonight's cards on their paper: the set's name, how long the talk is, and
/// every card in the deck, whole, with how many where there is more than one.
/// One button.
class LobbyCardsPaper extends StatelessWidget {
  const LobbyCardsPaper({
    super.key,
    required this.title,
    required this.length,
    required this.cards,
    required this.big,
    required this.label,
    required this.onTap,
  });

  /// The set's name; null for a deck of the host's own.
  final String? title;
  final String? length;

  /// In the deck's order.
  final Map<RoleId, int> cards;
  final bool big;

  /// What a tap does, for a screen reader.
  final String label;
  final VoidCallback? onTap;

  /// A role's picture, upright.
  static const _shape = 0.75;
  static const _gap = 4.0;

  /// Further apart they are no longer one deck.
  static const _widest = 14.0;

  /// The columns the cards stand in, how wide each card is then and what lies
  /// between the columns: as large as the paper allows, its whole width filled.
  static ({int columns, double width, double between}) grid(
    int cards,
    Size room,
  ) {
    var best = (columns: 1, width: 0.0, between: _gap);
    for (var columns = 2; columns <= 5; columns++) {
      final rows = (cards / columns).ceil();
      final width = math.min(
        (room.width - _gap * (columns - 1)) / columns,
        (room.height - _gap * (rows - 1)) / rows * _shape,
      );
      final between = (room.width - width * columns) / (columns - 1);
      if (width > best.width && between <= _widest) {
        best = (columns: columns, width: width, between: between);
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final held = [
      for (final MapEntry(key: role, value: count) in cards.entries)
        count > 1 ? '${role.displayName} $count' : role.displayName,
    ];
    return Semantics(
      container: true,
      button: onTap != null,
      label:
          (onTap == null ? '' : '$label ') +
          [?title, ?length, ...held].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: Pressable(
        enabled: onTap != null,
        builder: (context, press, child) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: PressSink(press: press, by: PressSink.dip, child: child!),
        ),
        child: PaperSheet(LobbyPaper.navy, child: Builder(builder: _content)),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final type = context.skin.typography;
    final ink = context.ground.text;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Space.sm,
        big ? Space.smPlus : Space.sm,
        Space.sm,
        Space.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title case final title?)
            FitLine(
              title,
              alignment: AlignmentDirectional.centerStart,
              style: type.title.copyWith(color: ink),
            ),
          if (length case final length?)
            FitLine(
              length,
              alignment: AlignmentDirectional.centerStart,
              style: type.caption.copyWith(color: ink),
            ),
          const SizedBox(height: Space.xs),
          Expanded(
            child: LayoutBuilder(
              builder: (context, room) {
                final way = grid(cards.length, room.biggest);
                return Wrap(
                  spacing: way.between - 0.01,
                  runSpacing: _gap,
                  children: [
                    for (final MapEntry(key: role, value: count)
                        in cards.entries)
                      SizedBox(
                        width: way.width,
                        height: way.width / _shape,
                        child: _Thumb(role: role, count: count),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.role, required this.count});

  final RoleId role;
  final int count;

  static const _badge = 15.0;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      ArtPicture(context.roleArt(role)),
      if (count > 1)
        Positioned(
          right: 0,
          top: 0,
          width: _badge,
          height: _badge,
          child: ColoredBox(
            color: context.skin.night.text,
            child: Center(
              child: Text(
                '$count',
                textScaler: TextScaler.noScaling,
                style: context.skin.typography.badge.copyWith(
                  color: BoardPaper.ink,
                  height: 1,
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
