---
name: implement-spec
description: When a spec has tickets on the frontier (every blocker done): each built by a fresh helper, on a spec branch when players see it.
---

# Implement a spec

1. **Read the spec and its tickets as a graph.** Done when you can name the frontier: every
   ticket whose blockers are done.
2. **One explorer first** when a spec has several tickets: its notes go on branch `plans`, a
   folder per spec, and every builder's brief points there, so builders implement.
3. **Spec branch.** A spec that changes what players see or how the server behaves gets
   `spec/<name>`: each ticket merges into it by pull request with its checks green; when main
   moves, a pull request from `main` itself merges it in. Tool and docs work goes to main.
4. **A fresh builder per ticket**, in its own worktree from the spec branch (or main), then a
   fresh reviewer. In the background; whenever the
   frontier moves, start what it unblocked. Done when every ticket is merged and closed.
   Fix only what blocks (`docs/dev/running-the-work.md`, "What blocks a piece"): at most two rounds of
   fixes per ticket, then ship what passes and file the rest as later tickets;
   going further is the owner's call.
5. **End of a spec branch**: one review of the whole spec, `just play-through origin/spec/<name>`,
   pictures of the whole on the owner's board, then ONE pull request to main.
6. **Clean up**: close the spec, remove its worktrees. Done when `git worktree list` shows none
   of the spec's.

Until `docs/dev/rulesets/spec-branches.json` is imported, merge only on green.
