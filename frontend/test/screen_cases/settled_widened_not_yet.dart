/// What settled_test.dart found when it was widened (29 November 2026) to
/// every phone in `sweepSizes` and to landmarks matched across a screen swap,
/// and the states did not hold yet. A key is exact, `<state id>@<size>` as
/// `sizeLabel` says it, one per state and phone that moved then, each with
/// what it finds. A to-do that only shrinks: nothing is added to it
/// (screen_registry_test.dart) and an entry that holds now fails until it is
/// taken off (settled_test.dart).
const settledWidenedNotYet = {
  '02-table-seats-lowered@360x640':
      '"Scan to join" and the glyph beside it move 55 px up in frame 10',
  '03-deck-seats-8@360x640':
      '"Scan to join" and the glyph beside it move 55 px up in frame 10',
  '03-deck-alone@360x640': '"Scan to join" and "Code" move 3 px up in frame 10',
  '03-deck-lengths@360x640':
      '"Scan to join" and "Code" move 3 px up in frame 10',
  '03-deck-practice-switched@360x640':
      '"Scan to join" and "Code" move 3 px up in frame 10',
};

/// The key of [id] at the phone [size] (as `sizeLabel` says it).
String settledWidenedKey(String id, String size) => '$id@$size';

/// Whether [id] at [size] (as `sizeLabel` says it) is on the to-do.
bool settledWidenedWaits(String id, String size) =>
    settledWidenedNotYet.containsKey(settledWidenedKey(id, size));
