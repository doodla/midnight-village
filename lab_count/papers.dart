// Throwaway: the kept papers counted (never committed).
import 'dart:convert';

import 'bare_js_stub.dart' if (dart.library.js_interop) 'bare_js_web.dart';
import 'design_system/primitives/paper_surface.dart';

final _q = Uri.base.queryParameters;
int papersMib = int.tryParse(_q['mib'] ?? '') ?? 12;
String papersGame = _q['n'] ?? 'ten';
String papersMoment = '';
final papersMarks = <List<Object?>>[];
void papersMark(String moment, String what) {
  if (what == 'go') {
    papersMoment = moment;
    PaperSurface.peak = PaperSurface.keptNow;
  }
  papersMarks.add([moment, what, bareNow(), PaperSurface.keptNow, PaperSurface.peak, PaperSurface.refusedNow, PaperSurface.refused.length, PaperSurface.oversize.length, PaperSurface.limit ~/ 262144]);
  if (what == 'end') papersMoment = '';
  bareSay('mvMarks', jsonEncode(papersMarks));
}
