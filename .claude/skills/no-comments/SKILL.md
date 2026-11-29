---
name: no-comments
description: At hand-over, sort the comments a change adds, edits or makes untrue (delete the safe ones, keep the ones that carry knowledge, list the rest), file by file by the sorter's rules. The change only, never the whole repo.
---

# No comments

Scope: the comments on the lines your change adds or edits, and the comments it makes
untrue. Never the rest of the repo; never generated files. Carry on without approval.

1. **List the files**: `python3 tool/comment_rows.py --files`. It reads your working tree
   against the main it was built on (`--range A..B` for commits, `-- <paths>` to narrow) and
   prints each file with the lines where the change added a comment, generated files left out.
2. **Sort each file yourself**: read `.claude/skills/no-comments/sorter.md` once (its rules
   live there only), then per file write its rows to an answer file in your scratchpad. A
   helper has no Agent tool, so no sorter can be sent.
3. **Check the answers**: run
   `python3 tool/comment_rows.py <answer files>` with the same range and paths. It drops a row
   whose quotes are not where it says, lists comments no row judged, never deletes an
   always-kept line (a `Guard file` marker, a generated header, a spec link, a licence) or a
   suppression, gives the same words one verdict, and prints the counts and the applied,
   proposed and review lists. A file under "Sort again": sort it once more; what still
   fails goes to review.
4. **Check five applied deletions** against the code. One that is wrong: tighten its class in
   `tool/empty_comments.py`.
5. **A row proposes; code applies only the provably empty** (`--apply`). You decide
   each proposed one, and delete a "why" only when a test or a name in this change says it.
   Run `just piece-check`, and commit the deletions on their own.
6. **Report in the hand-over**: applied / proposed / kept / review counts, the lists, and each
   "do not change this" comment kept. Such a comment becomes a check through the `correct`
   skill, or it stays.
