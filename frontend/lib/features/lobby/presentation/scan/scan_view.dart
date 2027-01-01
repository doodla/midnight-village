import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/router/back_policy.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/busy_glow.dart';
import '../../../../design_system/primitives/fit_line.dart';
import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/screen_frame.dart';
import '../../../../design_system/primitives/viewfinder.dart';
import '../../../../design_system/skin/ground.dart';
import '../../../../design_system/skin/skin.dart';
import '../../domain/table_link.dart';
import 'code_scanner.dart';

/// 01b Scan: the camera, in a paper window on the night's ground, and
/// nothing to read while it looks (Back is a glyph, so is the light, where
/// the camera has one).
///
/// - The camera is made by [makeScanner], started when this is built and
///   stopped the moment a code is read or this goes. Behind it is the night's
///   own village (the frame's), and no second picture.
/// - A code that is a table's link or a bare code ([tableCodeFrom]) is
///   "found": the camera stops, the code stands in the window at once and the
///   corners snap in round it (no fade through an empty window), and [onCode]
///   is told at once (no beat is waited out). Anything else a camera sees is ignored, silently.
/// - Where the camera cannot be used (refused, none, a page that may not):
///   the window shows a shuttered window, one calm line says so, and "Type the code"
///   ([onType]) is the way on. Never a dead end.
/// - [joining]: the table is being joined with the code that was found.
class ScanView extends StatefulWidget {
  const ScanView({
    super.key,
    required this.makeScanner,
    this.code,
    required this.onCode,
    required this.onBack,
    required this.onType,
    this.joining = false,
  });

  /// Makes the camera when this opens (nothing is touched before), and this
  /// ends it with the screen.
  final CodeScannerFactory makeScanner;

  /// A code already read (this screen was rebuilt while its join was on its
  /// way): shown as found, with no camera.
  final String? code;

  /// A table's code, in capitals, was read.
  final ValueChanged<String> onCode;

  /// The Back glyph and the phone's Back.
  final VoidCallback onBack;

  /// "Type the code": the camera cannot be used.
  final VoidCallback onType;

  final bool joining;

  @override
  State<ScanView> createState() => _ScanViewState();
}

class _ScanViewState extends State<ScanView> with WidgetsBindingObserver {
  late String? _code = widget.code;
  ScanProblem? _problem;
  CodeScanner? _scanner;
  Widget? _camera;

  ModalRoute<dynamic>? _route;
  bool _onStage = false;
  bool _left = false;

  bool get _looking =>
      !_left &&
      _code == null &&
      _problem == null &&
      _onStage &&
      _route?.isCurrent != false;

  bool get _here => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    _onStage =
        Visibility.of(context) &&
        TickerMode.valuesOf(context).enabled &&
        !BackMute.of(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A hidden tab may get no more frames until it comes back.
    setState(_sync);
  }

  void _sync() {
    if (!_looking) return _release();
    // A permission prompt can borrow focus. Leave its answer to this
    // camera, but never accept a detection while the page is inactive.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive &&
        _scanner?.running.value != true) {
      return;
    }
    if (!_here) return _release();
    if (_scanner != null) return;
    final scanner = _scanner = widget.makeScanner();
    scanner.running.addListener(_started);
    // Hide and return can happen without a frame in between. The new
    // camera needs its own widget, controller and event subscription.
    _camera = KeyedSubtree(
      key: ObjectKey(scanner),
      child: scanner.view(
        onText: (text) {
          if (!identical(_scanner, scanner) || !_looking || !_here) return;
          // The shared detection stream subscribes before startup finishes.
          if (!scanner.running.value) return;
          final code = tableCodeFrom(text);
          if (code == null) return;
          setState(() => _code = code);
          unawaited(scanner.stop());
          widget.onCode(code);
        },
        onProblem: (problem) {
          if (!identical(_scanner, scanner) || !_looking) return;
          setState(() => _problem = problem);
          _release();
        },
      ),
    );
  }

  void _started() {
    final scanner = _scanner;
    if (scanner == null || !scanner.running.value || _here) return;
    // An inactive permission request became a live camera. Wait only until
    // its notification has returned, then recheck this exact opening.
    scheduleMicrotask(() {
      if (identical(_scanner, scanner) && !_here) setState(_sync);
    });
  }

  // Retire the callbacks first. Disposing also cancels a pending start,
  // for which the plugin's stop alone would do nothing.
  void _release() {
    final scanner = _scanner;
    _scanner = null;
    _camera = null;
    scanner?.running.removeListener(_started);
    scanner?.dispose();
  }

  void _back() {
    _left = true;
    _release();
    widget.onBack();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BackHandler(onBack: _back, child: _view(context));

  Widget _view(BuildContext context) {
    final skin = context.skin;
    final ground = skin.ground(GroundKind.night);
    final problem = _problem;
    final code = _code;
    final paper = skin.ground(GroundKind.paper);

    final Widget inside;
    if (code != null) {
      // The code stands in the window, in the paper's ink; the table is on
      // its way once a name is typed.
      inside = ColoredBox(
        key: const ValueKey('found'),
        color: ground.paper,
        child: Stack(
          children: [
            if (widget.joining) const Positioned.fill(child: BusyGlow()),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(Space.lg),
                child: FitLine(
                  code,
                  style: skin.typography.heroCode.copyWith(color: paper.text),
                ),
              ),
            ),
          ],
        ),
      );
    } else if (problem != null) {
      inside = const ShutteredWindow(key: ValueKey('off'));
    } else {
      inside = _camera ?? const SizedBox.expand();
    }

    return ScreenFrame(
      ground: GroundKind.night,
      fitsHeight: true,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.xl,
        children: [
          Row(
            children: [
              GlyphButton(
                glyph: (ink) => Icon(Icons.arrow_back, color: ink),
                semanticLabel: ScanCopy.back,
                onPressed: _back,
                size: ButtonSize.regular,
              ),
              const Spacer(),
              if (_scanner case final scanner? when code == null)
                ValueListenableBuilder(
                  valueListenable: scanner.light,
                  builder: (context, light, _) =>
                      light == LightState.unavailable
                      ? const SizedBox.shrink()
                      : GlyphButton(
                          glyph: (ink) => Icon(Icons.flash_on, color: ink),
                          semanticLabel: ScanCopy.light,
                          lit: light == LightState.on,
                          onPressed: scanner.toggleLight,
                          size: ButtonSize.regular,
                        ),
                ),
            ],
          ),
          // The window and its one line, in the middle of what is left.
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                spacing: Space.xl,
                children: [
                  Flexible(
                    child: Semantics(
                      label:
                          code ?? (problem == null ? ScanCopy.looking : null),
                      liveRegion: true,
                      child: Viewfinder(
                        found: code != null,
                        // No fade between the camera and the code: that would
                        // pass through an empty window. The corners snap in.
                        child: inside,
                      ),
                    ),
                  ),
                  if (problem != null)
                    Semantics(
                      liveRegion: true,
                      child: FitWords(
                        ScanCopy.cameraOff,
                        textAlign: TextAlign.center,
                        style: skin.typography.bodyLarge.copyWith(
                          color: ground.text,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (problem != null)
          PrimaryButton(
            label: ScanCopy.typeCode,
            onPressed: widget.onType,
            size: ButtonSize.large,
          ),
      ],
    );
  }
}
