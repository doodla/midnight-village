# Evening counter (unfinished, a throwaway tool)

Counts, over a whole evening of ten in Chrome, which parts are built or painted
again though they show the same.

1. `git apply evening.patch` (written against main of 2026-12-25; it makes the
   phone_frames build a debug one), copy `evening.dart.txt`
   beside the app's main file, named evening.dart.
2. `PHONE_FRAMES_BUILD=js PHONE_FRAMES_DRIVER=$PWD/tool/phone_frames/hill_game.py
   tool/phone_frames/run.sh --table ten --boxes <map.json> --cpu 1 --out <ten.json>`
3. `python3 rank.py.txt <ten.json> 15` ranks them.

It counts parts, never milliseconds: a debug build says nothing about speed.
Never merge the patch.
