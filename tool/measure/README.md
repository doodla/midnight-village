# Counting scripts (work in progress, not wired in)

Rough one-off scripts behind the numbers of 24 and 25 December. No recipe or check runs them.
Read one before use: dates and pull request numbers are written inside.

- `ship.py`: first push to live for a list of pull requests, and the longest waits of each.
- `rounds.py`: GitHub's test rounds: how long, how long the worst job waited, how they ended.
- `flow.py`, then `own2.py`: merged pull requests, and the time from their own first commit to merge.
- `anatomy.py`: where the minutes of a session's helpers went (reads that session's own records).
- `told.py WORD ...`: what this session was told about something, compactions included.
- `week_marks.sh [hours]`: open pieces that clash with main, and player changes that went live.
  On 1 January 2027, 09:10 UTC: 11 of 22 clash; 3 player changes live in 100 hours.
