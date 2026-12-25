part of 'setup_board.dart';

/// Every role as its picture, the ones in tonight's game lit.
class _Roles extends StatelessWidget {
  const _Roles({
    required this.roles,
    required this.columns,
    required this.big,
    required this.onRole,
    required this.onLongPress,
    required this.point,
    required this.pointsOut,
  });

  final List<SetupRole> roles;
  final int columns;
  final bool big;
  final ValueChanged<RoleId>? onRole;
  final ReadRole onLongPress;
  final Animation<double> point;
  final bool pointsOut;

  /// The names in one size: the largest at which the longest stands whole.
  TextStyle _nameStyle(BuildContext context, double room) {
    final style = context.skin.typography.badge.copyWith(
      fontSize: big ? 16 : 14,
      height: 1.2,
      letterSpacing: -0.2,
    );
    var widest = 0.0;
    for (final role in roles) {
      final painter = TextPainter(
        text: TextSpan(text: role.role.displayName, style: style),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: TextDirection.ltr,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return style.copyWith(
      fontSize: style.fontSize! * math.min(1, room / (widest + 1)),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) {
      const across = Space.xs;
      final wide = (room.maxWidth - across * (columns - 1)) / columns;
      final rows = (roles.length / columns).ceil();
      final scrolls = columns < 4;
      var down = big ? Space.sm : Space.xs;
      var tall = wide * 1.16;
      if (scrolls) {
        // Half a row shows at the lower edge, never none of the next.
        final shown = (room.maxHeight / (tall + down) - 0.5).round() + 0.5;
        if (shown + 0.5 < rows) tall = room.maxHeight / shown - down;
      } else {
        tall = math.min(
          wide * 4 / 3,
          (room.maxHeight - down * (rows - 1)) / rows,
        );
        down = math.min(14, (room.maxHeight - tall * rows) / (rows - 1));
      }
      final name = _nameStyle(context, wide - 2 * SetupRoleCard.beside);
      final grid = Column(
        spacing: down,
        children: [
          for (var row = 0; row < rows; row++)
            SizedBox(
              height: tall,
              child: Row(
                spacing: across,
                children: [
                  for (final role in roles.skip(row * columns).take(columns))
                    SizedBox(
                      width: wide - 0.01,
                      height: tall,
                      child: SetupRoleCard(
                        role,
                        large: scrolls,
                        name: name,
                        onTap: switch (onRole) {
                          final onRole? => () => onRole(role.role),
                          null => () => onLongPress(context, role.role),
                        },
                        onLongPress: () => onLongPress(context, role.role),
                        point: point,
                        points: pointsOut == role.count > 0,
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
      return scrolls ? SingleChildScrollView(child: grid) : grid;
    },
  );
}

class SetupRoleCard extends StatelessWidget {
  const SetupRoleCard(
    this.role, {
    super.key,
    required this.large,
    required this.name,
    required this.onTap,
    required this.onLongPress,
    required this.point,
    required this.points,
  });

  /// The paper left and right of a name.
  static const beside = 3.0;

  final SetupRole role;
  final bool large;
  final TextStyle name;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final Animation<double> point;

  /// It is one of those that light when the count is wrong.
  final bool points;

  bool get _wolf => role.role.team == TeamId.werewolf;

  @override
  Widget build(BuildContext context) {
    final held = role.count > 0;
    final bone = context.skin.night.text;
    final red = context.skin.night.danger;
    final called = role.role.displayName;
    return Semantics(
      container: true,
      button: true,
      selected: held,
      label: role.count > 1 ? '$called ${role.count}' : called,
      onTap: onTap,
      onLongPress: onLongPress,
      excludeSemantics: true,
      child: Pressable(
        builder: (context, press, child) =>
            PressSettle(press: press, child: child!),
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(debugOwner: this),
                  (recognizer) => recognizer.onTap = onTap,
                ),
            FingerTimedLongPress:
                GestureRecognizerFactoryWithHandlers<FingerTimedLongPress>(
                  () => FingerTimedLongPress(
                    duration: RoleCard.holdDelay,
                    debugOwner: this,
                  ),
                  (recognizer) => recognizer.onLongPress = onLongPress,
                ),
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ArtPicture(context.roleArt(role.role)),
              _shade(context, held),
              Align(
                alignment: Alignment.bottomCenter,
                child: ColoredBox(
                  color: !held
                      ? const Color(0xFF171942)
                      : _wolf
                      ? red
                      : bone,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: beside,
                      vertical: 1,
                    ),
                    child: FitLine(
                      called,
                      style: name.copyWith(
                        color: held && !_wolf ? context.skin.paper.text : bone,
                      ),
                    ),
                  ),
                ),
              ),
              if (role.most > 1)
                Positioned(
                  right: 4,
                  top: 4,
                  child: _Marks(
                    count: role.count,
                    most: role.most,
                    ink: _wolf ? const Color(0xFFD94A3C) : bone,
                    large: large,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Dark over a card that is not in; when the count is wrong, the light goes
  /// once over the cards that would mend it. Reduced motion: it only stands
  /// there for that moment.
  Widget _shade(BuildContext context, bool held) {
    const dark = 0.62;
    final still = MediaQuery.disableAnimationsOf(context);
    final light = context.skin.night.accent;
    return AnimatedBuilder(
      animation: point,
      builder: (context, _) {
        final on = points && point.isAnimating
            ? still
                  ? 1.0
                  : math.sin(point.value * math.pi)
            : 0.0;
        if (held && on == 0) return const SizedBox.shrink();
        return ColoredBox(
          color: held
              ? light.withValues(alpha: 0.45 * on)
              : Color.lerp(
                  const Color(0xFF0D0F26).withValues(alpha: dark),
                  light.withValues(alpha: 0.4),
                  on,
                )!,
        );
      },
    );
  }
}

/// A small card for every copy there is; the ones that are in are lit.
class _Marks extends StatelessWidget {
  const _Marks({
    required this.count,
    required this.most,
    required this.ink,
    required this.large,
  });

  final int count;
  final int most;
  final Color ink;
  final bool large;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xE60D0F26),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          for (var i = 0; i < most; i++)
            SizedBox(
              width: large ? 13 : 10,
              height: large ? 18 : 14,
              child: ColoredBox(
                color: i < count ? ink : const Color(0xFF5D6084),
              ),
            ),
        ],
      ),
    ),
  );
}
