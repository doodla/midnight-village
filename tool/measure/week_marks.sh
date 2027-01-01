#!/usr/bin/env bash
# The two numbers of the one-week trial with fewer sessions. From the repo's root:
#   bash tool/measure/week_marks.sh [hours]   (24 when not given)
set -euo pipefail
hours="${1:-24}"
repo="doodla/midnight-village"
git fetch -q origin '+refs/heads/*:refs/remotes/origin/*'
main="$(PYTHONPATH=tool python3 -c 'from change_base import MAIN; print(MAIN)')"

all=0 clash=0
while read -r number branch; do
  all=$((all + 1))
  code=0
  git merge-tree --write-tree "$main" "origin/$branch" >/dev/null || code=$?
  if ((code == 1)); then
    clash=$((clash + 1))
    echo "  clashes with main: #$number $branch"
  elif ((code > 1)); then
    echo "  could not be tried: #$number $branch" >&2
    exit 1
  fi
done < <(gh api "repos/$repo/pulls?state=open&per_page=100" \
  --jq '.[] | "\(.number) \(.head.ref)"')
echo "open pieces that clash with main: $clash of $all"

felt=0 tools=0
for commit in $(git log --first-parent --since="$hours hours ago" --format=%H origin/live-app); do
  if git diff --name-only "$commit^" "$commit" |
    grep -E '^frontend/(lib|assets|web)/|^backend/apps/' | grep -qv '/tests/'; then
    felt=$((felt + 1))
  else
    tools=$((tools + 1))
  fi
done
echo "live in the last $hours hours: $felt player changes, $tools others"
