#!/usr/bin/env bash
# run.sh <clean throwaway worktree> <sha> <out>: counts one side; writes <out>-true.json
set -euo pipefail
L=$(cd "$(dirname "$0")" && pwd); R=$1; cd "$R"; git checkout -qf --detach "$2"; git clean -fdq; cd frontend; flutter pub get > /dev/null
python3 "$L/lab.py" "$PWD" count
INV_OUT=$3 flutter test --no-pub --dart-define=ENV=dev --plain-name 'count connected true' test/inv/count_test.dart
