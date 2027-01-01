import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/router/back_policy.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/upright.dart';
import 'package:midnight_village/design_system/primitives/viewfinder.dart';
import 'package:midnight_village/features/lobby/presentation/scan/code_scanner.dart';
import 'package:midnight_village/features/lobby/presentation/scan/scan_view.dart';

import '../../../helpers/fake_code_scanner.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';

const _code = 'V9YC2J';

// A callback already queued before the camera was closed.
class _Camera extends FakeCodeScanner {
  late ValueChanged<ScanProblem> fail;

  @override
  Widget view({
    required ValueChanged<String> onText,
    required ValueChanged<ScanProblem> onProblem,
  }) {
    fail = onProblem;
    return super.view(onText: onText, onProblem: onProblem);
  }
}

class _Scan {
  final seen = <String>[];
  final opened = <_Camera>[];
  int backs = 0;

  Widget view() => ScanView(
    makeScanner: () {
      final camera = _Camera();
      opened.add(camera);
      return camera;
    },
    onCode: seen.add,
    onBack: () => backs++,
    onType: () {},
  );
}

void main() {
  testWidgets('mounted under a hidden tab, the camera waits for resume', (
    tester,
  ) async {
    final scan = _Scan();
    final state = tester.binding.handleAppLifecycleStateChanged;
    state(AppLifecycleState.inactive);
    state(AppLifecycleState.hidden);
    // A frame was queued just before the tab disappeared.
    tester.binding.scheduleForcedFrame();
    await pumpSkinned(tester, scan.view());
    expect(find.byType(ScanView), findsOneWidget);
    expect(scan.opened, isEmpty);
    state(AppLifecycleState.inactive);
    expect(scan.opened, isEmpty);
    state(AppLifecycleState.resumed);
    await tester.pump();
    expect(scan.opened.single.started, isTrue);
  });

  testWidgets(
    'sleep releases the camera without a frame and retires its callbacks',
    (tester) async {
      final scan = _Scan();
      await pumpSkinned(tester, scan.view());
      final old = scan.opened.single;
      final state = tester.binding.handleAppLifecycleStateChanged;
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.paused);
      expect(old.started, isFalse);
      expect(old.disposed, isTrue);
      old.see(_code);
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.opened, hasLength(2));
      old.fail(ScanProblem.refused);
      old.see(_code);
      expect(scan.seen, isEmpty);
      final now = scan.opened.last;
      now.see(_code);
      expect(now.stopped, isTrue);
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.opened, hasLength(2));
      expect(scan.seen, [_code]);
    },
  );

  testWidgets(
    'a route above the scanner blocks results even before its first frame',
    (tester) async {
      final scan = _Scan();
      await pumpSkinned(tester, scan.view());
      final camera = scan.opened.single;
      final nav = Navigator.of(tester.element(find.byType(ScanView)));
      final closed = nav.push<void>(
        RawDialogRoute<void>(
          pageBuilder: (_, _, _) => const SizedBox.shrink(),
          transitionDuration: Duration.zero,
          barrierDismissible: false,
        ),
      );
      camera.see(_code);
      expect(scan.seen, isEmpty);
      await tester.pump();
      expect(camera.disposed, isTrue);
      final state = tester.binding.handleAppLifecycleStateChanged;
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.opened, hasLength(1));
      nav.pop();
      await tester.pump();
      await closed;
      expect(scan.opened, hasLength(2));
      scan.opened.last.see(_code);
      expect(scan.seen, [_code]);
    },
  );

  testWidgets('the turn sign covers the scanner and stops the camera', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final scan = _Scan();
    await pumpSkinned(tester, Upright(child: scan.view()));
    final camera = scan.opened.single;
    tester.view.physicalSize = const Size(640, 280);
    await tester.pump();
    expect(find.byType(ScanView), findsNothing);
    expect(camera.disposed, isTrue);
    camera.see(_code);
    tester.view.physicalSize = const Size(360, 640);
    await tester.pump();
    expect(scan.opened, hasLength(2));
    expect(scan.seen, isEmpty);
  });

  testWidgets('the departing screen retires its camera before the fade ends', (
    tester,
  ) async {
    final scan = _Scan();
    final child = scan.view();
    await pumpSkinned(tester, BackMute(muted: false, child: child));
    final old = scan.opened.single;
    await pumpSkinned(tester, BackMute(muted: true, child: child));
    expect(old.disposed, isTrue);
    old.see(_code);
    expect(scan.seen, isEmpty);
  });

  testWidgets(
    'Back closes before a queued detection, including after disposal',
    (tester) async {
      final scan = _Scan();
      await pumpSkinned(
        tester,
        BackPolicy(rule: BackRule.leavesApp, child: scan.view()),
      );
      final old = scan.opened.single;
      await tester.binding.handlePopRoute();
      expect(scan.backs, 1);
      expect(old.disposed, isTrue);
      old.see(_code);
      await tester.pumpWidget(const SizedBox.shrink());
      old.see(_code);
      expect(scan.seen, isEmpty);
    },
  );

  testWidgets('a refusal survives hiding without asking for permission again', (
    tester,
  ) async {
    final scan = _Scan();
    await pumpSkinned(tester, scan.view());
    scan.opened.single.fail(ScanProblem.refused);
    final state = tester.binding.handleAppLifecycleStateChanged;
    state(AppLifecycleState.inactive);
    state(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text(ScanCopy.typeCode), findsOneWidget);
    expect(scan.opened, hasLength(1));
    expect(scan.seen, isEmpty);
  });

  testWidgets('a delayed grant while inactive releases without another frame', (
    tester,
  ) async {
    final scan = _Scan();
    await pumpSkinned(tester, scan.view());
    final pending = scan.opened.single..started = false;
    final state = tester.binding.handleAppLifecycleStateChanged;
    state(AppLifecycleState.inactive);
    expect(pending.disposed, isFalse);
    pending.started = true;
    pending.see(_code);
    await tester.idle();
    expect(pending.disposed, isTrue);
    expect(pending.started, isFalse);
    expect(scan.opened, hasLength(1));
    state(AppLifecycleState.resumed);
    await tester.pump();
    expect(scan.opened, hasLength(2));
    pending.see(_code);
    expect(scan.seen, isEmpty);
    scan.opened.last.see(_code);
    expect(scan.seen, [_code]);
  });

  testWidgets(
    'a queued grant cannot retire a replacement or reopen after Back',
    (tester) async {
      final scan = _Scan();
      await pumpSkinned(tester, scan.view());
      final state = tester.binding.handleAppLifecycleStateChanged;
      final old = scan.opened.single..started = false;
      state(AppLifecycleState.inactive);
      old.started = true;
      state(AppLifecycleState.hidden);
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.opened, hasLength(2));
      expect(scan.opened.last.started, isTrue);
      await pressLikeAFinger(
        tester,
        find.byWidgetPredicate(
          (w) => w is GlyphButton && w.semanticLabel == ScanCopy.back,
        ),
      );
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.backs, 1);
      expect(scan.opened, hasLength(2));
      expect(scan.opened.last.disposed, isTrue);
    },
  );

  testWidgets(
    'a permission prompt can borrow focus, hiding cancels the pending camera',
    (tester) async {
      final scan = _Scan();
      await pumpSkinned(tester, scan.view());
      final pending = scan.opened.single..started = false;
      final state = tester.binding.handleAppLifecycleStateChanged;
      state(AppLifecycleState.inactive);
      pending.see(_code);
      expect(scan.seen, isEmpty);
      expect(pending.disposed, isFalse);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.opened, hasLength(1));
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.hidden);
      expect(pending.disposed, isTrue);
      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await tester.pump();
      expect(scan.opened, hasLength(2));
      pending.see(_code);
      pending.fail(ScanProblem.refused);
      scan.opened.last.see(_code);
      expect(scan.seen, [_code]);
    },
  );
}
