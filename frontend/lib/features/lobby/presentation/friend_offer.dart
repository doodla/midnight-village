import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show ColorFilterLayer, PaintingContext, RenderProxyBox;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../design_system/feel/press.dart';
import '../../../design_system/layout/space.dart';
import '../../../design_system/primitives/primary_button.dart' show ButtonSize;
import '../../../design_system/primitives/secondary_button.dart';
import '../../../design_system/primitives/twine.dart';
import '../../../design_system/skin/skin.dart';

/// What a tap on a friend's house brought: one paper slip that hangs from
/// their name. A tap on it does it; a finger anywhere else puts it away.
@immutable
class FriendOffer {
  const FriendOffer({
    required this.id,
    required this.label,
    required this.onTap,
    required this.onAway,
    this.busy = false,
  });

  /// The friend's.
  final int id;
  final Words label;
  final VoidCallback onTap;
  final VoidCallback onAway;
  final bool busy;
}

/// A friend's house and name ([child]) that a finger may tap, and the
/// [offer] hanging from it, if one does.
class OfferedPlace extends StatefulWidget {
  const OfferedPlace({
    super.key,
    required this.onTap,
    required this.offer,
    required this.name,
    required this.low,
    required this.child,
  });

  /// Null: nothing to do for them.
  final VoidCallback? onTap;
  final FriendOffer? offer;

  /// Where the name's slip ends, from the top left of [child].
  final Offset name;

  /// Where the row's lowest slip ends: the offer hangs under every name.
  final double low;
  final Widget child;

  @override
  State<OfferedPlace> createState() => _OfferedPlaceState();
}

class _OfferedPlaceState extends State<OfferedPlace> {
  final _portal = OverlayPortalController();
  final _slip = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.offer != null) _portal.show();
  }

  @override
  void didUpdateWidget(OfferedPlace old) {
    super.didUpdateWidget(old);
    final offered = widget.offer != null;
    if (offered == (old.offer != null)) return;
    // An overlay is never told to change while the page is being built.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || offered != (widget.offer != null)) return;
      if (!offered) return _portal.hide();
      _portal.show();
      SchedulerBinding.instance.addPostFrameCallback((_) => _comeIntoView());
    });
  }

  /// On a short screen the slip would hang over the foot: the page goes up by
  /// as much as it lacks.
  void _comeIntoView() {
    if (!mounted) return;
    final page = Scrollable.maybeOf(context);
    final slip = _slip.currentContext?.findRenderObject();
    final view = page?.context.findRenderObject();
    if (page == null || slip is! RenderBox || view is! RenderBox) return;
    final foot = view.localToGlobal(Offset(0, view.size.height)).dy;
    final end = slip.localToGlobal(Offset(0, slip.size.height)).dy + Space.md;
    if (end <= foot) return;
    final position = page.position;
    final to = math.min(position.pixels + end - foot, position.maxScrollExtent);
    MediaQuery.disableAnimationsOf(context)
        ? position.jumpTo(to)
        : position.animateTo(to, duration: Motion.quick, curve: Motion.curve);
  }

  Widget _hang(BuildContext context, OverlayChildLayoutInfo info) {
    final offer = widget.offer;
    if (offer == null) return const SizedBox.shrink();
    final at = MatrixUtils.transformPoint(
      info.childPaintTransform,
      widget.name,
    );
    final top = at.dy + widget.low - widget.name.dy + Space.smPlus;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: Twine(
              route: TwineRoute.straight(
                at - const Offset(0, Space.xs),
                Offset(at.dx, top + Space.xs),
              ),
            ),
          ),
        ),
        CustomSingleChildLayout(
          delegate: _UnderName(Offset(at.dx, top)),
          child: TapRegion(
            groupId: this,
            onTapOutside: (_) => offer.onAway(),
            child: SecondaryButton(
              key: _slip,
              label: offer.label,
              size: ButtonSize.compact,
              busy: offer.busy,
              onPressed: offer.onTap,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    final place = onTap == null
        ? widget.child
        : MergeSemantics(
            child: Semantics(
              button: true,
              expanded: widget.offer != null,
              child: Pressable(
                builder: (context, press, child) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap,
                  child: PressSink(
                    press: press,
                    by: PressSink.dip,
                    child: child,
                  ),
                ),
                child: widget.child,
              ),
            ),
          );
    return TapRegion(
      groupId: this,
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: _hang,
        child: place,
      ),
    );
  }
}

/// Centred under the name, inside the page's margins.
class _UnderName extends SingleChildLayoutDelegate {
  const _UnderName(this.at);

  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints room) =>
      BoxConstraints(maxWidth: math.max(0, room.maxWidth - Space.gutter * 2));

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (at.dx - child.width / 2).clamp(
      Space.gutter,
      math.max(Space.gutter, size.width - Space.gutter - child.width),
    ),
    at.dy,
  );

  @override
  bool shouldRelayout(_UnderName old) => at != old.at;
}

/// What an offer hangs over steps back into the night while it does ([on]):
/// darker, still solid paper. At rest it draws as if this were not there.
class StepsBack extends StatelessWidget {
  const StepsBack({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: on ? 1 - context.skin.dimmed : 0),
    duration: Motion.within(context, Motion.quick),
    curve: Motion.curve,
    child: child,
    builder: (context, dark, child) =>
        _Darker(context.skin.night.ground.withValues(alpha: dark), child),
  );
}

class _Darker extends SingleChildRenderObjectWidget {
  const _Darker(this.shade, Widget? child) : super(child: child);

  final Color shade;

  @override
  _RenderDarker createRenderObject(BuildContext context) =>
      _RenderDarker(shade);

  @override
  void updateRenderObject(BuildContext context, _RenderDarker renderObject) =>
      renderObject.shade = shade;
}

class _RenderDarker extends RenderProxyBox {
  _RenderDarker(this._shade);

  Color _shade;
  set shade(Color value) {
    if (value == _shade) return;
    final composited = alwaysNeedsCompositing;
    _shade = value;
    if (composited != alwaysNeedsCompositing) {
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _shade.a > 0;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_shade.a == 0) {
      layer = null;
      return super.paint(context, offset);
    }
    layer = context.pushColorFilter(
      offset,
      ColorFilter.mode(_shade, BlendMode.srcATop),
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}
