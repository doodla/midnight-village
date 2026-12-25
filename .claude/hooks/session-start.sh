#!/usr/bin/env bash
# SessionStart hook (and tool/setup_env.sh): turns the commit gate on, starts
# Postgres when it is installed and down (it is down after every container restart),
# says which hand-over died with the machine (tool/handover_died.py), and clears the
# build output of finished worktrees (tool/tidy.py).
# Points git at the tracked hooks (`core.hooksPath` = .claude/hooks/git, shared by
# every worktree of the clone) when it points anywhere else, and makes the hook
# files executable. Brings a checkout with nothing of its own up to the branch it is built on
# (tool/change_base.py --ref: its hooks and instructions are old), and warns, one line each,
# when it cannot and when a hook the settings run is missing.
# Silent otherwise, one plain line on failure, and it never fails the session: it
# always exits 0.
# usage: .claude/hooks/session-start.sh [checkout]   (default: $CLAUDE_PROJECT_DIR, else here)
dir="${1:-${CLAUDE_PROJECT_DIR:-$(pwd)}}"
want=".claude/hooks/git"
{
  root="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || exit 0  # not a git checkout
  [ -d "$root/$want" ] || exit 0  # a checkout from before the git hooks
  chmod +x "$root/$want"/* "$root/.claude/hooks/"*.sh 2>/dev/null
  if [ "$(git -C "$root" config --get core.hooksPath 2>/dev/null)" != "$want" ]; then
    git -C "$root" config core.hooksPath "$want" 2>/dev/null \
      || echo "Could not turn on the commit gate: run 'git config core.hooksPath $want' in $root."
  fi
  # Every hook and guard this session runs, and every instruction it reads first, comes
  # from this checkout: behind the branch it is built on (main, or its spec branch), they
  # are old (four sessions sat 47 to 70 commits behind and read past the warning). So it is
  # moved on, only forward and only when nothing in it is unfinished: no commit of its own,
  # no file changed or new, on a branch, no bisect or rebase under way, and no ignored file
  # main would write over. Else it says so.
  base="$("$root/tool/change_base.py" --ref 2>/dev/null)"
  if [ -n "$base" ] && git -C "$root" rev-parse -q --verify "refs/remotes/$base" >/dev/null; then
    timeout 5 git -C "$root" fetch -q origin "${base#origin/}"
    behind=$(git -C "$root" rev-list --count "HEAD..refs/remotes/$base")
    if [ "${behind:-0}" -gt 0 ]; then
      own="$(git -C "$root" rev-parse --absolute-git-dir)"
      if [ -z "$(git -C "$root" status --porcelain || echo unknown)" ] \
        && git -C "$root" symbolic-ref -q HEAD >/dev/null \
        && [ ! -e "$own/BISECT_LOG" ] && [ ! -e "$own/rebase-merge" ] && [ ! -e "$own/rebase-apply" ] \
        && timeout 4 git -C "$root" merge -q --ff-only --no-overwrite-ignore "refs/remotes/$base" >/dev/null; then
        echo "$root was $behind commits behind $base and is up to date now: read CLAUDE.md again if you go by it."
      else
        echo "WARNING: $root is $behind commits behind $base and was left as it is (unfinished work in it, or no branch), so this session's hooks and instructions are that old. Work in a fresh worktree from $base."
      fi
    fi
  fi
  # A hook the settings name but this checkout lacks would pass in silence: say which.
  if [ -f "$root/.claude/settings.json" ]; then
    for f in $(grep -o '\.claude/[A-Za-z0-9_./-]*\.\(py\|sh\)' "$root/.claude/settings.json" | sort -u); do
      [ -f "$root/$f" ] || echo "WARNING: guard missing: .claude/settings.json runs $f, which $root does not have, so that guard is off."
    done
  fi
  if command -v pg_isready >/dev/null && command -v service >/dev/null && ! pg_isready -q; then
    service postgresql start >/dev/null || true
  fi
  # A hand-over that died with the machine: its file says so, and a line here how to go on.
  if [ -x "$root/tool/handover_died.py" ]; then
    (cd "$root" && timeout 5 tool/handover_died.py)
  fi
  # Worktrees gone quiet (no source change for hours, no process in them) lose their build
  # output, about a gigabyte each: in the background, so the session does not wait for it.
  if [ -x "$root/tool/tidy.py" ]; then
    (cd "$root" && tool/tidy.py --quiet >/dev/null 2>&1 &)
  fi
} 2>/dev/null
exit 0
