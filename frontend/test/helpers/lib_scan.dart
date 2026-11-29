// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/token.dart';

/// The one listing of the app's files every scan of `lib/` reads, the Dart
/// twin of `checkout_files` (tool/repo_files.py): a test states its pattern,
/// this states what is read. Its own test (lib_scan_test.dart) holds it to
/// git's list of `lib/`, so no scan reads an incomplete set; a test's own
/// loop over `lib/` fails fixture_sources_test.dart.
///
/// Every file below the folders [under] (of `frontend/`), sorted, with one of
/// [suffixes] (none: every file); [deep] false: each folder's own files only;
/// [generated] false: no `.g.dart` or `.freezed.dart`.
///
/// [allowed] are the files, or folders ending in `/`, the rule does not read,
/// each with why. An entry without a reason, or that names nothing listed,
/// throws: a skip is never silent and never outlives its file.
List<LibFile> libFiles({
  List<String> under = const ['lib'],
  Map<String, String> allowed = const {},
  Set<String> suffixes = const {'.dart'},
  bool deep = true,
  bool generated = true,
}) {
  final listed = [
    for (final folder in under)
      for (final path in _listing(folder, deep))
        if (suffixes.isEmpty || suffixes.any(path.endsWith))
          if (generated || !_generated.any(path.endsWith)) path,
  ];
  for (final MapEntry(key: entry, value: why) in allowed.entries) {
    if (why.trim().length < _minReason) {
      throw ArgumentError('$entry is allowed without a reason: say why');
    }
    final names = entry.endsWith('/')
        ? listed.any((path) => path.startsWith(entry))
        : listed.contains(entry);
    if (!names) {
      throw ArgumentError(
        '$entry is allowed but names nothing in ${under.join(', ')}: '
        'take it off (a folder ends with /)',
      );
    }
  }
  bool skipped(String path) => allowed.keys.any(
    (entry) => entry.endsWith('/') ? path.startsWith(entry) : path == entry,
  );
  return [
    for (final path in listed)
      if (!skipped(path)) _files.putIfAbsent(path, () => LibFile._(path)),
  ];
}

/// [source] with every comment blanked to spaces, its strings whole: offsets
/// and line numbers stay those of the file.
String withoutComments(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final out = source.split('');
  void blank(Token? comment) {
    for (var c = comment; c != null; c = c.next) {
      for (var i = c.offset; i < c.end && i < out.length; i++) {
        if (out[i] != '\n' && out[i] != '\r') out[i] = ' ';
      }
    }
  }

  for (Token? t = unit.beginToken; t != null; t = t.next) {
    blank(t.precedingComments);
    if (t.isEof) break;
  }
  return out.join();
}

/// A file of a scan: its path from `frontend/` (`lib/main.dart`), its text as
/// written, and its code (comments blanked: [withoutComments]).
class LibFile {
  LibFile._(this.path);

  final String path;

  late final String text = File(path).readAsStringSync();
  late final List<String> lines = text.split('\n');
  late final String code = withoutComments(text);
  late final List<String> codeLines = code.split('\n');

  @override
  String toString() => path;
}

/// What the reason of an allowed entry is at least, as in tool/guard_edits.py.
const _minReason = 10;
const _generated = ['.g.dart', '.freezed.dart'];
final _files = <String, LibFile>{};
final _listings = <(String, bool), List<String>>{};

List<String> _listing(String folder, bool deep) => _listings.putIfAbsent(
  (folder, deep),
  () {
    final dir = Directory(folder);
    if (!dir.existsSync()) {
      throw ArgumentError('$folder is no folder: a scan of it reads nothing');
    }
    final paths = [
      for (final entity in dir.listSync(recursive: deep))
        if (entity is File) entity.path.replaceAll(r'\', '/'),
    ]..sort();
    if (paths.isEmpty) {
      throw ArgumentError('$folder holds no file: a scan of it reads nothing');
    }
    return paths;
  },
);
