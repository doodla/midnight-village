import 'dart:js_interop';

@JS('performance.now')
external double now();
@JS('__part')
external void part(
  double step,
  double steps,
  double fill,
  double sort,
  double make,
  double draw,
);

/// The lab's switches, from the address.
final lab = Uri.base.queryParameters;
final String _skip = lab['skip'] ?? '';

/// Half of the passes this sha has, the steps as they are.
int passes(int n) => lab['half'] == null ? n : n ~/ 2;
final bool noStep = _skip == 'step', empty = _skip == 'all';
final bool noDraw = _skip.contains('draw'), noSums = _skip.contains('sums');
final bool quiet = lab['quiet'] != null;
double tStep = 0, nStep = 0, tFill = 0, tMake = 0;
