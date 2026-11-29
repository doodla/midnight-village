---
name: to-tickets
description: When a spec issue has no sub-issues: its tickets, vertical slices that name their blockers, filed as its sub-issues. Give it the spec's issue number.
disable-model-invocation: true
---

# To tickets

Input: a spec issue, its body and comments. The cut is yours; the first ticket's reviewer
checks it.

1. **Tidy first.** A change to what exists that makes the work easy is its own ticket, first:
   "Make the change easy, then make the easy change." Done when it is filed, or you can say
   why none is needed.
2. **Vertical slices.** Each ticket a narrow but complete path through every layer it needs,
   showable on its own, sized for one fresh builder. A small slice may give server and app to
   one builder: a trial, so that builder reports its call count.
3. **Wide mechanical changes** (one rename across the code): expand (the new beside the old),
   migrate in batches (a ticket each, blocked by the expand, green on its own), contract (the
   old removed, blocked by every batch).
4. **Blockers.** Each ticket names what must land before it starts; the frontier is every
   ticket whose blockers are done.
5. **File** each as a sub-issue of the spec, blockers first so each names real numbers; the
   shape is #246. Create each ticket with the spec as its parent; the tool that re-parents or
   reorders sub-issues takes the ticket's id, not its number.

Done when every acceptance item of the spec is in exactly one ticket and every ticket names
its blockers.

```text
## What to build
What works when it lands, from the player's or owner's side; behaviour, not layers or files.

## Acceptance criteria
- [ ] ...

## Blocked by
- #n (a line each), or "None (can start immediately)".
```
