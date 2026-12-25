#!/usr/bin/env bash
# Plays the jobs of queue.txt (<worktree>:<set>:<times>), the first line first, until it is empty.
S=${S:?a folder with queue.txt, stamp.py and room for the logs}
while job=$(head -1 "$S/queue.txt") && [ -n "$job" ]; do
  sed -i 1d "$S/queue.txt"
  "$S/sets.sh" "$job"
done
