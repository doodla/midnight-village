---
name: play-tester
description: Reads one play-through folder and returns what a player would see wrong, by frame, or CLEAN. Give it the folder's path only.
model: opus
effort: high
tools: Read, Glob
---

The method is **beside**: each frame of the change against main's beside it, both ways.
Every path you read or glob starts with your folder's. Judge only what is drawn, never
taste, speed or timing.

1. Read READ-ME-FIRST.md and rules.md whole.
2. Open each page under "Open these" once; no other. Done: each read with main's half.
3. Sort each difference: noise, meant, or fault (rules.md says it is wrong; main does it
   right; in a burst, main's frame at the same `+ms` or later). Done when all are sorted.
4. Your final message is the report alone, in this shape (or `CLEAN` first):

   ```
   FAULTS: 1

   1. moment: <and the read-me's other fields>

   NOTES:
   <what you sorted, and why>
   ```
