import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/broken_part.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/square_foot.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/features/game/presentation/shell/card_frame.dart';

import '../../helpers/finger.dart';
import '../../helpers/pump_skinned.dart';

class _Breaks extends StatelessWidget {
  const _Breaks();

  @override
  Widget build(BuildContext context) => throw StateError('broken');
}

void main() {
  late int startedOver;
  late ErrorWidgetBuilder before;

  setUp(() {
    startedOver = 0;
    before = ErrorWidget.builder;
  });

  /// Draws [child], in which only [_Breaks] breaks, [times] over.
  Future<void> pump(WidgetTester tester, Widget child, {int times = 1}) async {
    ErrorWidget.builder = (_) => BrokenPart(startOver: () => startedOver++);
    await pumpSkinned(tester, child);
    expect(
      tester.takeException(),
      times == 1 ? isStateError : contains('Multiple exceptions ($times)'),
    );
    await tester.pump(const Duration(seconds: 1));
    ErrorWidget.builder = before;
  }

  testWidgets('a screen that broke offers "Try again", and nothing is tried by '
      'itself', (tester) async {
    await pump(tester, const SizedBox.expand(child: _Breaks()));
    await tester.pump(const Duration(minutes: 5));
    expect(startedOver, 0);

    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await tester.pump(const Duration(seconds: 1));
    expect(startedOver, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a small part that broke is left out; the rest goes on', (
    tester,
  ) async {
    await pump(
      tester,
      const Column(
        children: [
          Text('Ana'),
          SizedBox(height: 40, child: _Breaks()),
          Text('Ben'),
        ],
      ),
    );
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
  });

  /// The one "Try again" on a small phone, in full on the page and pressed.
  Future<Rect> offered(
    WidgetTester tester,
    Widget screen, {
    Size phone = const Size(360, 640),
    int times = 1,
  }) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, screen, times: times);
    final sign = find.text(BannerCopy.tryAgain);
    expect(sign, findsOneWidget);
    final at = tester.getRect(sign);
    expect(at.expandToInclude(Offset.zero & phone), Offset.zero & phone);
    await pressLikeAFinger(tester, sign);
    await tester.pump(const Duration(seconds: 1));
    expect(startedOver, 1);
    await tester.pumpWidget(const SizedBox());
    return at;
  }

  for (final (width, height) in [(360.0, 640.0), (1280.0, 800.0)]) {
    testWidgets('a scrolling body that broke (02, 03) offers it, at $width '
        'wide', (tester) async {
      await offered(
        tester,
        ScreenFrame(
          ground: GroundKind.night,
          dress: Dress.paper,
          body: const _Breaks(),
          actions: [PrimaryButton(label: DeckCopy.done, onPressed: () {})],
        ),
        phone: Size(width, height),
      );
    });
  }

  testWidgets('many parts of a scrolling body that broke offer it once, and '
      'what did not break stays', (tester) async {
    await offered(
      tester,
      const ScreenFrame(
        ground: GroundKind.night,
        dress: Dress.paper,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [Text('Ana'), _Breaks(), _Breaks(), _Breaks()],
        ),
      ),
      times: 3,
    );
  });

  testWidgets('a broken ornament no finger reaches leaves the sign to what '
      'broke beside it', (tester) async {
    await offered(
      tester,
      const ScreenFrame(
        ground: GroundKind.night,
        dress: Dress.paper,
        body: SizedBox(
          height: 300,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(child: _Breaks()),
              _Breaks(),
            ],
          ),
        ),
      ),
      times: 2,
    );
  });

  testWidgets('a broken ornament alone is left out', (tester) async {
    await pump(
      tester,
      const Stack(
        fit: StackFit.expand,
        children: [
          Text('Ana'),
          IgnorePointer(child: _Breaks()),
        ],
      ),
    );
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
  });

  testWidgets('the next broken row has the sign when the first is well again', (
    tester,
  ) async {
    final well = ValueNotifier(false);
    addTearDown(well.dispose);
    await pump(
      tester,
      ScreenFrame(
        ground: GroundKind.night,
        dress: Dress.paper,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder(
              valueListenable: well,
              builder: (_, isWell, _) =>
                  isWell ? const Text('Ana') : const _Breaks(),
            ),
            const _Breaks(),
          ],
        ),
      ),
      times: 2,
    );
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);

    well.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Ana'), findsOneWidget);
    final sign = find.text(BannerCopy.tryAgain);
    expect(sign, findsOneWidget);
    await pressLikeAFinger(tester, sign);
    await tester.pump(const Duration(seconds: 1));
    expect(startedOver, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a body laid out anew that breaks again still offers it', (
    tester,
  ) async {
    for (final host in [true, false]) {
      await pump(
        tester,
        ScreenFrame(
          ground: GroundKind.night,
          dress: Dress.paper,
          body: KeyedSubtree(key: ValueKey(host), child: const _Breaks()),
        ),
      );
      expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a main button that broke (04) has it in its place, at text '
        'x$scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final at = await offered(
        tester,
        CardFrame(
          dress: Dress.paper,
          countdown: null,
          board: (_, _) => const Text('Ana'),
          actions: const [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_Breaks()],
            ),
          ],
        ),
      );
      expect(at.top, greaterThan(500));
    });

    testWidgets('so has one on the cobbles (08, 09), beside the horn, at text '
        'x$scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final at = await offered(
        tester,
        const ScreenFrame(
          ground: GroundKind.night,
          dress: Dress.paper,
          bleed: true,
          topSlot: ClockBanner(title: TalkCopy.headline, countdown: null),
          fitsHeight: true,
          minBodyHeight: 200,
          foot: SquareFoot(action: _Breaks(), beside: Text('horn')),
          body: Text('Ana'),
        ),
      );
      expect(at.top, greaterThan(500));
    });
  }

  testWidgets('a sign that cannot be drawn either draws nothing, once', (
    tester,
  ) async {
    var signs = 0;
    ErrorWidget.builder = (_) {
      signs++;
      return BrokenPart(startOver: () {});
    };
    // No skin above it: its lantern and its scrap throw.
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: _Breaks()),
    );
    await tester.pump(const Duration(seconds: 1));
    ErrorWidget.builder = before;
    expect(tester.takeException(), isNotNull);
    expect(signs, inInclusiveRange(2, 4));
    expect(find.text(BannerCopy.tryAgain), findsNothing);
  });
}
