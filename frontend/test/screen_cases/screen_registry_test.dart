import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lib_scan.dart';
import '../helpers/screen_sweep.dart';

import 'not_yet_swept.dart';
import 'reach_not_yet.dart';
import 'settled_not_yet.dart';
import 'settled_widened_not_yet.dart';
import 'sweep_run.dart';

// Every screen state `just screens` draws is swept (sweep_run.dart) unless it
// is on the to-do list in not_yet_swept.dart, so a new state is swept the
// moment it is in the catalogue: there is no second place to add it. The
// to-do list only shrinks: what is on it is still a state of the catalogue,
// and nothing is on it that main's list did not have. So with settled_test's
// to-do (settled_not_yet.dart), whose keys are id prefixes, and its widened
// to-do (settled_widened_not_yet.dart), whose keys are exact, and the reach
// rule's to-do (reach_not_yet.dart), whose keys are the kit's pieces.

const _list = 'test/screen_cases/not_yet_swept.dart';
const _settledList = 'test/screen_cases/settled_not_yet.dart';
const _widenedList = 'test/screen_cases/settled_widened_not_yet.dart';
const _reachList = 'test/screen_cases/reach_not_yet.dart';

final _key = RegExp(r"^\s*'([^']+)':", multiLine: true);

/// The widened to-do as first committed (29 November 2026), held as the
/// digest of each key ([_digest]) so that no key can join it unseen while
/// the branch it was built on has no list to compare with: one that is not
/// here was added. Once that branch has the list, it is the comparison.
const _widenedFirst = {
  'e1865c7d',
  '6b17f3e5',
  '22eccb4d',
  '321d9827',
  '43b03253',
};

/// FNV-1a, 32 bits, of [key]'s UTF-8, in hex.
String _digest(String key) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(key)) {
    h = ((h ^ b) * 16777619) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// The keys of a to-do list on the branch this one is built on (main, or its
/// spec branch: tool/change_base.py), or null when git cannot say (no git, no
/// origin/main, or that branch has no list yet).
Set<String>? _onMainsList([String list = _list]) {
  final prefix = Process.runSync('git', ['rev-parse', '--show-prefix']);
  if (prefix.exitCode != 0) return null;
  final path = '${(prefix.stdout as String).trim()}$list';
  // Where this branch left main, not main as it is now: the list on main
  // only shrinks, so a branch that is merely behind it would seem to have
  // added what main has since taken off.
  final left = Process.runSync('python3', ['../tool/change_base.py']);
  final base = left.exitCode == 0 ? (left.stdout as String).trim() : '';
  if (base.isEmpty) return null;
  final shown = Process.runSync('git', ['show', '$base:$path']);
  if (shown.exitCode != 0) return null;
  return {for (final m in _key.allMatches(shown.stdout as String)) m.group(1)!};
}

void main() {
  test('the to-do list names only states the sweep would hold', () {
    final swept = {for (final e in sweptEntries()) e.id};
    final stale = [
      for (final id in notYetSwept.keys)
        if (!swept.contains(id)) id,
    ];
    expect(
      stale,
      isEmpty,
      reason:
          'Not a swept state of the catalogue (renamed, removed, or a '
          'component sheet page): take it off $_list.',
    );
  });

  test('the to-do list only shrinks: nothing on it that main did not have', () {
    final onMain = _onMainsList();
    if (onMain == null) {
      markTestSkipped('no list at origin/main to compare with');
      return;
    }
    final added = [
      for (final id in notYetSwept.keys)
        if (!onMain.contains(id)) id,
    ];
    expect(
      added,
      isEmpty,
      reason:
          'A screen state was put on the to-do list. A new or changed state '
          'meets the screen rules (test/helpers/screen_sweep.dart) before it '
          'is handed over: fix what the sweep says. The list is for states '
          'that failed before the rules were written.',
    );
  });

  test('the settled to-do names only screens the sweep holds', () {
    final swept = [for (final e in sweptEntries()) e.id];
    final stale = [
      for (final prefix in settledNotYet.keys)
        if (!swept.any((id) => id.startsWith(prefix))) prefix,
    ];
    expect(
      stale,
      isEmpty,
      reason: 'No swept state starts with these: take them off $_settledList.',
    );
  });

  test('the settled to-do only shrinks: each key narrows one main had', () {
    final onMain = _onMainsList(_settledList);
    if (onMain == null) {
      markTestSkipped('no settled list at origin/main to compare with');
      return;
    }
    final added = [
      for (final prefix in settledNotYet.keys)
        if (!onMain.any(prefix.startsWith)) prefix,
    ];
    expect(
      added,
      isEmpty,
      reason:
          'Something was put on $_settledList, or a key there was widened. '
          'A state meets the settled rules (test/helpers/settled_parts.dart) '
          'before it is handed over: fix what settled_test.dart says.',
    );
  });

  test('the widened settled to-do names one swept state at one phone each', () {
    final swept = {for (final e in sweptEntries()) e.id};
    final phones = {for (final s in sweepSizes) sizeLabel(s)};
    bool exact(String key) => switch (key.split('@')) {
      [final id, final at] => swept.contains(id) && phones.contains(at),
      _ => false,
    };
    final wrong = [
      for (final key in settledWidenedNotYet.keys)
        if (!exact(key)) key,
    ];
    expect(
      wrong,
      isEmpty,
      reason:
          'frontend/$_widenedList: these are not `<state id>@<size>` for one swept '
          'state and one of ${phones.join(', ')} (a prefix would park states '
          'nobody named). Fix: take them off, or write the one state and '
          'phone that moves.',
    );
  });

  test('the widened settled to-do only shrinks: nothing is added to it', () {
    final onMain = _onMainsList(_widenedList);
    final added = [
      for (final key in settledWidenedNotYet.keys)
        if (onMain == null
            ? !_widenedFirst.contains(_digest(key))
            : !onMain.contains(key))
          key,
    ];
    expect(
      added,
      isEmpty,
      reason:
          'frontend/$_widenedList: an entry was added: ${added.join(', ')}. '
          'Fix the '
          'state, do not park it: settled_test.dart says what moves '
          '(test/helpers/settled_parts.dart, its rules).',
    );
  });

  test('the reach to-do names only pieces the kit has', () {
    final kit = [
      for (final f in libFiles(under: const ['lib/design_system'])) f.code,
    ].join('\n');
    final stale = [
      for (final piece in reachNotYet.keys)
        if (!RegExp('class $piece\\b').hasMatch(kit)) piece,
    ];
    expect(
      stale,
      isEmpty,
      reason: 'No class of lib/design_system: take them off $_reachList.',
    );
  });

  test('the reach to-do only shrinks: nothing on it that main did not have', () {
    final onMain = _onMainsList(_reachList);
    if (onMain == null) {
      markTestSkipped('no reach list at origin/main to compare with');
      return;
    }
    final added = [
      for (final piece in reachNotYet.keys)
        if (!onMain.contains(piece)) piece,
    ];
    expect(
      added,
      isEmpty,
      reason:
          'A piece was put on $_reachList. What a finger takes is 48 to touch '
          '(reachProblems, test/helpers/screen_sweep.dart): make it so.',
    );
  });
}
