Throwaway counter, never for main: drawing commands and corner points per picture in the recorded game of ten (test engine, 411x915 at 2.625).

    git worktree add --detach /tmp/count-tree origin/main
    just heavy --name count -- bash lab_count/run.sh /tmp/count-tree <sha> /tmp/count-a
    python3 lab_count/tab.py /tmp/count-a-true.json /tmp/count-b-true.json

`run.sh` overwrites that worktree each time.
In the JSON each picture of a moment has `ops` (who | kind: commands, points, and the same two for what stood still), `kept` (pixels of kept papers) and `made`
(papers newly made in that picture: size and who).
