---
name: implement-spec
description: Spec built ticket by ticket from the frontier by fresh helpers, on a spec branch when players see it.
disable-model-invocation: true
---

# Implement a spec

1. **Read the spec and its tickets as a graph.** Done when you can name the frontier: every
   ticket whose blockers are done.
2. **One explorer first** when a spec has several tickets: its notes go on branch `plans`, a
   folder per spec, and every builder's brief points there, so builders implement.
3. **Spec branch.** A spec that changes what players see or how the server behaves gets
   `spec/<name>`: each ticket merges into it by pull request with its checks green; when main
   moves, main is merged in (a plain merge). Tool and docs work merges to main ticket by ticket.
4. **A fresh builder per ticket**, in its own worktree from the spec branch (or main), from
   `just brief` to `just handover`, then a fresh reviewer. In the background; whenever the
   frontier moves, start what it unblocked. Done when every ticket is merged and closed.
5. **End of a spec branch**: one review of the whole spec, `just play-through spec/<name>`,
   pictures of the whole on the owner's board, then ONE pull request to main.
6. **Clean up**: close the spec, remove its worktrees. Done when `git worktree list` shows none
   of the spec's.

Until the workflows run for `spec/**` and the owner's ruleset covers it, GitHub does not hold
a spec branch: hold each ticket's pull request until you have seen its checks green.
