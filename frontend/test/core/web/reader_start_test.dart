import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/storage/tab_storage.dart';
import 'package:midnight_village/core/web/reader_start.dart';

// A screen reader switched on after a field has opened: the app starts once
// more with the reader on, so what is typed reaches it.

void main() {
  late MemoryTabStorage tab;
  late int reloads;
  late bool busy;
  late bool kept;
  SemanticsHandle? reader;

  setUp(() {
    tab = MemoryTabStorage();
    reloads = 0;
    busy = false;
    kept = true;
  });

  ReaderStart start({TabStorage Function()? openTab}) {
    final reads = ReaderStart(
      openTab: openTab ?? () => tab,
      reload: () async => reloads++,
      busy: () => busy,
      kept: (_) => kept,
    )..begin();
    addTearDown(reads.dispose);
    return reads;
  }

  Future<void> show(WidgetTester tester, {required bool field}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: field ? const TextField(autofocus: true) : const Text('Table'),
        ),
      ),
    );
    await tester.pump();
  }

  void readerOn() {
    reader = SemanticsBinding.instance.ensureSemantics();
  }

  void readerOff() {
    reader?.dispose();
    reader = null;
  }

  testWidgets('on the page whose field opened by itself: one new start, and '
      'none after it', (tester) async {
    start();
    await show(tester, field: true);
    expect(reloads, 0);

    readerOn();
    expect(reloads, 1);
    readerOff();
    readerOn();
    expect(reloads, 1);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('at a table, after a name was typed: nothing until the next '
      'field opens', (tester) async {
    start();
    await show(tester, field: true);
    await show(tester, field: false);

    readerOn();
    await tester.pump();
    expect(reloads, 0);

    await show(tester, field: true);
    expect(reloads, 1);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('before any field has opened: no new start', (tester) async {
    start();
    await show(tester, field: false);
    readerOn();
    await show(tester, field: true);
    expect(reloads, 0);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('something on its way holds the start until it is answered', (
    tester,
  ) async {
    final reads = start();
    await show(tester, field: true);
    busy = true;
    readerOn();
    reads.settled();
    await tester.pump(Duration.zero);
    expect(reloads, 0);

    busy = false;
    reads.settled();
    await tester.pump(Duration.zero);
    expect(reloads, 1);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('what a new start would lose is not lost: the next field to '
      'open starts it', (tester) async {
    final reads = start();
    kept = false;
    await show(tester, field: true);
    readerOn();
    reads.settled();
    await tester.pump(Duration.zero);
    final focus = FocusManager.instance.primaryFocus!..unfocus();
    await tester.pump();
    focus.requestFocus();
    await tester.pump();
    expect(reloads, 0, reason: 'the same field, half typed');

    await show(tester, field: false);
    await show(tester, field: true);
    expect(reloads, 1);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('whatever is done after it, a tab starts anew once', (
    tester,
  ) async {
    for (var page = 0; page < 5; page++) {
      final reads = start();
      for (var turn = 0; turn < 3; turn++) {
        await show(tester, field: true);
        readerOn();
        reads.settled();
        await tester.pump(Duration.zero);
        await show(tester, field: false);
        readerOff();
      }
      reads.dispose();
    }
    expect(reloads, 1);
  }, semanticsEnabled: false);

  testWidgets('put away, it hears nothing more', (tester) async {
    start().dispose();
    await show(tester, field: true);
    readerOn();
    await show(tester, field: false);
    await show(tester, field: true);
    expect(reloads, 0);
    expect(tab.read(ReaderStart.key), isNull);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('without a reader nothing happens', (tester) async {
    start();
    await show(tester, field: true);
    await show(tester, field: false);
    await show(tester, field: true);
    expect(reloads, 0);
    expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
  }, semanticsEnabled: false);

  testWidgets('a browser that keeps nothing is never started again', (
    tester,
  ) async {
    start(openTab: MemoryTabStorage.new);
    await show(tester, field: true);
    readerOn();
    expect(reloads, 0);
    readerOff();
  }, semanticsEnabled: false);

  testWidgets('the tab remembers: the next start has the reader on from the '
      'first frame', (tester) async {
    start();
    await show(tester, field: true);
    readerOn();
    readerOff();

    final again = start();
    expect(SemanticsBinding.instance.semanticsEnabled, isTrue);
    again.dispose();
    expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
  }, semanticsEnabled: false);
}
