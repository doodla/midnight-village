import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/models/role.dart';
import '../../../../design_system/primitives/art_picture.dart';
import '../../../../design_system/primitives/board_pieces.dart';
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/end_board_cards.dart';
import '../../domain/end_board_metrics.dart';
import '../../domain/game_outcome.dart';
import '../../domain/outcome_view.dart';
import 'end_night.dart';
import 'end_reveal.dart';

/// A trial: no Werewolf among the players. The Werewolf cards in the center
/// lie asleep; once the reveal is over they rise big over the dimmed board,
/// and sink back. Where somebody died, one eye opens with a grin, which they
/// keep. A touch ends it; with reduced motion, and on a board that plays no
/// reveal, the small cards only show the face they would end with.
class TryWolves extends StatefulWidget {
  const TryWolves({
    super.key,
    required this.outcome,
    required this.plan,
    required this.child,
  });

  /// Built with `--dart-define=TRY_WOLVES=true`.
  static bool on = const bool.fromEnvironment('TRY_WOLVES');

  static const bigKey = ValueKey('try-wolves-big');

  /// The four pictures, the same for every table: asleep, then awake.
  static List<ArtImage> art(Skin skin) => [
    for (final name in const ['sleep1', 'sleep2', 'wake1', 'wake2'])
      ArtImage(
        '${skin.art.end.folder}/end/try_$name.webp',
        pixels: const Size(576, 768),
      ),
  ];

  /// One decode for the big cards and the small.
  static const decodeAt = Size(_widest, _widest / _ratio);
  static const _widest = 210.0;
  static const _ratio = 3 / 4;

  final GameOutcome outcome;
  final EndBoardPlan? Function() plan;
  final Widget child;

  @override
  State<TryWolves> createState() => _TryWolvesState();
}

enum _Stage { before, up, done }

class _TryWolvesState extends State<TryWolves>
    with SingleTickerProviderStateMixin {
  // The motion, in milliseconds.
  static const _still = Duration(milliseconds: 400);
  static const _up = 520.0, _down = 420.0;
  static const _eyeAfter = 140.0, _eyeFor = 90.0;

  /// The small card and the big one pass into each other.
  static const _swap = 90.0;
  static const _least = 0.01;

  late final bool _died = !nobodyDiedIn(widget.outcome);
  late final double _hold = _died ? 1500 : 1700;
  late final double _total = _up + _hold + _down;
  late final List<int> _slots = [
    for (final (i, role) in widget.outcome.result.centerCards.indexed)
      if (role == RoleId.werewolf) i,
  ];

  late final _clock =
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: _total.round()),
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _end();
      });
  final _places = <int, BuildContext>{};
  final _box = GlobalKey();
  List<_Flight> _flights = const [];
  Rect _board = Rect.zero;
  Timer? _wait;
  var _stage = _Stage.before;
  var _revealed = false;

  static double _ease(double x) => (1 - math.cos(math.pi * x.clamp(0, 1))) / 2;
  double get _now => _clock.value * _total;
  double get _risen =>
      math.min(_ease(_now / _up), 1 - _ease((_now - _up - _hold) / _down));
  double get _breath => _now < _up
      ? 1
      : 1 + 0.02 * math.sin(math.pi * ((_now - _up) / _hold).clamp(0, 1));

  Animation<double> _fade(double Function() at) => _clock.drive(
    Animatable.fromCallback((_) => at().clamp(_least, 1).toDouble()),
  );
  late final _dim = _fade(() => _risen);
  late final _eye = _fade(() => (_now - _up - _eyeAfter) / _eyeFor);
  late final _big = _fade(() => math.min(_now, _total - _now) / _swap);
  late final _small = _clock.drive(
    Animatable.fromCallback(
      (_) => math.min(_now, _total - _now) <= _swap ? 1.0 : 0.0,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    final still = media.disableAnimations || media.accessibleNavigation;
    final night = EndNightScope.maybeOf(context)?.on ?? false;
    if (EndRevealScope.maybeOf(context) != null) {
      _revealed = true;
      return;
    }
    switch (_stage) {
      case _Stage.before when still || night || !_revealed || _slots.isEmpty:
        _wait?.cancel();
        _stage = _Stage.done;
      case _Stage.before:
        _wait ??= Timer(_still, _rise);
      case _Stage.up when still || night:
        _end();
      case _Stage.up || _Stage.done:
    }
  }

  void _rise() {
    final plan = widget.plan();
    final page = _box.currentContext?.findRenderObject() as RenderBox?;
    if (!mounted || _stage != _Stage.before) return;
    if (plan == null || page == null) return _finish();
    _board = Rect.fromLTWH(
      0,
      plan.boardTop - EndMetrics.roof,
      page.size.width,
      plan.viewHeight + EndMetrics.roof,
    );
    final n = _slots.length;
    final share = switch (n) {
      1 => 0.6,
      2 => 0.46,
      _ => 0.92 / n,
    };
    final seen = _board.height - EndMetrics.roof;
    final width = [
      page.size.width * share,
      TryWolves._widest,
      seen * 0.94 * TryWolves._ratio,
    ].reduce(math.min);
    final size = Size(width, width / TryWolves._ratio);
    final middle = Offset(page.size.width / 2, plan.boardTop + seen / 2);
    _flights = [
      for (final (k, slot) in _slots.indexed)
        if (_places[slot]?.findRenderObject() case final RenderBox small)
          _Flight(
            from: MatrixUtils.transformRect(
              small.getTransformTo(page),
              Offset.zero & small.size,
            ),
            lean: (slot - 1) * 0.02,
            to: middle + Offset((k - (n - 1) / 2) * width * 1.02, 0),
            turn: (n == 1 ? -2 : (k - (n - 1) / 2) * 7) * math.pi / 180,
            size: size,
            picture: k % 2,
          ),
    ];
    if (_flights.isEmpty) return _finish();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_touched);
    setState(() => _stage = _Stage.up);
    // Drawn once, all but unseen, before anything moves.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _stage == _Stage.up) unawaited(_clock.forward(from: 0));
    });
  }

  void _touched(PointerEvent event) {
    if (event is PointerDownEvent) _end();
  }

  void _finish() => setState(() => _stage = _Stage.done);

  void _end() {
    if (_stage != _Stage.up || !mounted) return;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    _clock.stop();
    _finish();
  }

  @override
  void dispose() {
    _wait?.cancel();
    if (_stage == _Stage.up) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_touched);
    }
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _WolvesScope(
    state: this,
    stage: _stage,
    child: Stack(
      key: _box,
      children: [
        Positioned.fill(child: widget.child),
        if (_stage == _Stage.up)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fromRect(
                      rect: _board,
                      child: FadeTransition(
                        opacity: _dim,
                        child: ColoredBox(
                          color: context.skin.night.ground.withValues(
                            alpha: 0.78,
                          ),
                        ),
                      ),
                    ),
                    for (final flight in _flights) _flying(context, flight),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _flying(BuildContext context, _Flight f) {
    final art = TryWolves.art(context.skin);
    return Positioned.fromRect(
      rect: Offset.zero & f.size,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, child) {
          final u = _risen;
          final at = Offset.lerp(f.from.center, f.to, u)!;
          final scale =
              (1 + (f.from.width / f.size.width - 1) * (1 - u)) * _breath;
          return Transform(
            transform: Matrix4.identity()
              ..translateByDouble(
                at.dx - f.size.width / 2,
                at.dy - f.size.height / 2,
                0,
                1,
              )
              ..translateByDouble(f.size.width / 2, f.size.height / 2, 0, 1)
              ..rotateZ(f.lean + (f.turn - f.lean) * u)
              ..scaleByDouble(scale, scale, 1, 1)
              ..translateByDouble(-f.size.width / 2, -f.size.height / 2, 0, 1),
            child: child,
          );
        },
        child: FadeTransition(
          opacity: _big,
          child: RepaintBoundary(
            child: _BigCard(
              key: TryWolves.bigKey,
              asleep: art[f.picture],
              awake: _died ? art[2 + f.picture] : null,
              eye: _eye,
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether nobody died.
bool nobodyDiedIn(GameOutcome outcome) =>
    endSeatsOf(outcome).every((s) => !s.died);

class _Flight {
  const _Flight({
    required this.from,
    required this.lean,
    required this.to,
    required this.turn,
    required this.size,
    required this.picture,
  });

  final Rect from;
  final double lean;
  final Offset to;
  final double turn;
  final Size size;
  final int picture;
}

/// Red paper round the picture, and a tab of it with the two lines.
class _BigCard extends StatelessWidget {
  const _BigCard({
    super.key,
    required this.asleep,
    required this.awake,
    required this.eye,
  });

  final ArtImage asleep;
  final ArtImage? awake;
  final Animation<double> eye;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final red = skin.parts.werewolfWonPaper;
    final ink = skin.parts.onTeamTag;
    final radius = BorderRadius.circular(skin.shape.radiusTiny);
    return DecoratedBox(
      decoration: BoxDecoration(color: red, borderRadius: radius),
      child: Padding(
        padding: const EdgeInsets.all(Space.xxs),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ArtPicture(asleep, decodeAt: TryWolves.decodeAt),
            if (awake case final awake?)
              FadeTransition(
                opacity: eye,
                child: ArtPicture(awake, decodeAt: TryWolves.decodeAt),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: red, borderRadius: radius),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.sm,
                      Space.xxs,
                      Space.sm,
                      0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          EndCopy.inTheCenter,
                          style: skin.typography.tag.copyWith(color: ink),
                        ),
                        Text(
                          RoleId.werewolf.displayName,
                          style: skin.typography.name.copyWith(color: ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WolvesScope extends InheritedWidget {
  const _WolvesScope({
    required this.state,
    required this.stage,
    required super.child,
  });

  final _TryWolvesState state;
  final _Stage stage;

  @override
  bool updateShouldNotify(_WolvesScope old) => stage != old.stage;
}

/// One center card of the foot as [card] draws it; a Werewolf's with the
/// trial's face under [TryWolves], and gone from its place while it is up.
class TryCenterCard extends StatelessWidget {
  const TryCenterCard({super.key, required this.slot, required this.card});

  final int slot;
  final BoardCard card;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_WolvesScope>();
    final order = scope?.state._slots.indexOf(slot) ?? -1;
    if (scope == null || order < 0) return card;
    final state = scope.state;
    state._places[slot] = context;
    final grins = state._died && scope.stage == _Stage.done;
    final face = BoardCard(
      role: card.role,
      strip: card.strip,
      paper: card.paper,
      size: card.size,
      portraitWidth: card.portraitWidth,
      rect: card.rect,
      angle: card.angle,
      stripHeight: card.stripHeight,
      semantics: card.semantics,
      picture: ArtPicture(
        TryWolves.art(context.skin)[order % 2 + (grins ? 2 : 0)],
        decodeAt: TryWolves.decodeAt,
        focus: const Alignment(0, 0.1),
      ),
    );
    return FadeTransition(
      opacity: scope.stage == _Stage.up
          ? state._small
          : kAlwaysCompleteAnimation,
      child: face,
    );
  }
}
