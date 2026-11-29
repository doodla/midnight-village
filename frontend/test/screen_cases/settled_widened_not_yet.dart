/// What settled_test.dart found when it was widened (29 November 2026) to
/// every phone in `sweepSizes` and to landmarks matched across a screen swap,
/// and the states did not hold yet: by id prefix, or `id@size` for one phone,
/// each with what it finds. A to-do that only shrinks: nothing is added to it
/// (screen_registry_test.dart) and an entry that holds now fails until it is
/// taken off (settled_test.dart).
const settledWidenedNotYet = {
  '01-join-closed':
      'the "table closed" notice lands between the name and the buttons '
      'after 01 has settled and pushes the form and the title up 37 px '
      '(411.43x784)',
  '01-join-link-elsewhere':
      'the opening from a link keeps the room of 01\'s "Join"; seated '
      'elsewhere, 01 shows "Go there" instead and the title moves 12 px up '
      '(411.43x784)',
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

/// Whether [id] at [size] (as `sizeLabel` says it) is on the to-do.
bool settledWidenedWaits(String id, String size) =>
    settledWidenedNotYet.keys.any((key) {
      final [prefix, ...at] = key.split('@');
      return id.startsWith(prefix) && (at.isEmpty || at.single == size);
    });
