import 'dart:convert';

/// How often the server beats, if [event] is its beat
/// (`{"type": "beat", "every": s, ...}`); null: any other frame.
Duration? beatIn(dynamic event) {
  if (event is! String || event.length > 200 || !event.contains('"beat"')) {
    return null;
  }
  try {
    final frame = jsonDecode(event);
    if (frame is! Map || frame['type'] != 'beat') return null;
    final every = frame['every'];
    return every is num && every > 0
        ? Duration(milliseconds: (every * 1000).round())
        : null;
  } on FormatException {
    return null;
  }
}
