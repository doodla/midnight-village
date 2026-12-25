part of 'setup_board.dart';

/// A value that can be moved, or only read ([onLower] and [onHigher] null at
/// that end of its range; [fixed]: this phone never moves it).
@immutable
class SetupStep {
  const SetupStep({
    required this.label,
    this.caption,
    required this.value,
    required this.widest,
    this.onLower,
    this.onHigher,
    this.onLabelLongPress,
    this.fixed = false,
  });

  final String label;
  final String? caption;
  final String value;

  /// The widest it ever says, so its signs never move.
  final String widest;
  final VoidCallback? onLower;
  final VoidCallback? onHigher;

  /// A hold on its name.
  final VoidCallback? onLabelLongPress;
  final bool fixed;
}

/// A name and its value, with a sign on each side of it that moves it.
class _StepRow extends StatelessWidget {
  const _StepRow(
    this.step, {
    required this.big,
    required this.widest,
    this.fit = (name: 1, caption: 1),
    this.lines = 1,
  });

  final SetupStep step;
  final bool big;
  final String widest;

  /// How much smaller the names of a list are set, and what is under them, so
  /// that the longest (or, [byWord], the longest word) stands on its line and
  /// all are one size ([fitting]).
  final ({double name, double caption}) fit;

  /// The most lines a name may take, and what is under it.
  final int lines;

  static TextStyle _value(BuildContext context, {required bool big}) =>
      context.skin.typography.bodyStrong.copyWith(
        color: context.ground.text,
        fontSize: big ? 19 : 16.5,
        height: 1,
      );

  static TextStyle _name(BuildContext context, {required bool big}) =>
      context.skin.typography.name.copyWith(
        color: context.ground.text,
        fontSize: big ? 21 : 17,
        height: 1.08,
      );

  static TextStyle _caption(BuildContext context) => context
      .skin
      .typography
      .caption
      .copyWith(color: context.ground.text, fontSize: 14, height: 1.15);

  static ({double name, double caption}) fitting(
    BuildContext context,
    List<SetupStep> steps, {
    required String widest,
    required double room,
    required bool big,
    bool byWord = false,
  }) {
    final beside =
        room -
        Space.xs -
        2 * Sizes.finger -
        _wide(context, widest, _value(context, big: big)) -
        Space.xxs;
    double fits(Iterable<String> words, TextStyle style) {
      var longest = 0.0;
      final parts = byWord ? words.expand((text) => text.split(' ')) : words;
      for (final word in parts) {
        longest = math.max(longest, _wide(context, word, style));
      }
      return math.min(1, beside / (longest + 1));
    }

    return (
      name: fits(steps.map((step) => step.label), _name(context, big: big)),
      caption: fits(steps.map((step) => step.caption ?? ''), _caption(context)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final value = _value(context, big: big);
    final caption = step.caption;
    final named = _name(context, big: big);
    Widget name = FitWords(
      step.label,
      maxLines: lines,
      style: named.copyWith(fontSize: named.fontSize! * fit.name),
    );
    if (step.onLabelLongPress case final hold?) {
      name = Semantics(
        container: true,
        onLongPress: hold,
        child: RawGestureDetector(
          gestures: {
            FingerTimedLongPress:
                GestureRecognizerFactoryWithHandlers<FingerTimedLongPress>(
                  () => FingerTimedLongPress(duration: kLongPressTimeout),
                  (recognizer) => recognizer.onLongPress = hold,
                ),
          },
          child: name,
        ),
      );
    }
    return Row(
      children: [
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              name,
              if (caption != null)
                FitWords(
                  caption,
                  maxLines: lines,
                  style: _caption(context).copyWith(fontSize: 14 * fit.caption),
                ),
            ],
          ),
        ),
        const SizedBox(width: Space.xs),
        if (step.fixed)
          FitLine(step.value, style: value)
        else ...[
          _Sign(plus: false, big: big, onTap: step.onLower),
          SizedBox(
            width: _wide(context, widest, value) + Space.xxs,
            child: FitLine(step.value, style: value),
          ),
          _Sign(plus: true, big: big, onTap: step.onHigher),
        ],
      ],
    );
  }

  static double _wide(BuildContext context, String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// A minus or a plus on a disc of bone paper; dim at the end of the range.
class _Sign extends StatelessWidget {
  const _Sign({required this.plus, required this.big, required this.onTap});

  final bool plus;
  final bool big;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: plus ? SpokenCopy.higher : SpokenCopy.lower,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      builder: (context, press, child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: PressSink(press: press, by: PressSink.dip, child: child!),
      ),
      child: SizedBox.square(
        dimension: Sizes.finger,
        child: CustomPaint(
          painter: _SignPainter(
            plus: plus,
            across: big ? 40 : 34,
            paper: onTap == null
                ? const Color(0xFF50547F)
                : context.skin.night.text,
            ink: context.skin.paper.text,
          ),
        ),
      ),
    ),
  );
}

class _SignPainter extends CustomPainter {
  const _SignPainter({
    required this.plus,
    required this.across,
    required this.paper,
    required this.ink,
  });

  final bool plus;
  final double across;
  final Color paper;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    canvas.drawCircle(middle, across / 2, Paint()..color = paper);
    final bar = Paint()..color = ink;
    canvas.drawRect(
      Rect.fromCenter(center: middle, width: 12, height: 2.6),
      bar,
    );
    if (plus) {
      canvas.drawRect(
        Rect.fromCenter(center: middle, width: 2.6, height: 12),
        bar,
      );
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) =>
      old.plus != plus ||
      old.across != across ||
      old.paper != paper ||
      old.ink != ink;
}
