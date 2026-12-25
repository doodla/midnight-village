#!/usr/bin/env bash
# usage: sets.sh <worktree>:<set>:<times> ...   one after another, each on its own server
S=${S:?a folder with queue.txt, stamp.py and room for the logs}
for job in "$@"; do
  IFS=: read -r w set times more <<< "$job"  # more: extra arguments, as "--text 1.6"
  if [ "$w" = pause ]; then echo "== pause, $set s"; sleep "$set"; continue; fi
  cd /home/user/$w || exit 1
  PLAYTEST_H2=8014 setsid tool/playtest/serve.sh > >(python3 -u "$S/stamp.py" > "$S/serve-$w.log") 2>&1 &
  server=$!
  up=0
  for _ in $(seq 1 400); do
    if curl -sko /dev/null https://127.0.0.1:8014/ && curl -so /dev/null http://127.0.0.1:8012/ \
      && curl -so /dev/null http://127.0.0.1:8011/; then up=1; break; fi
    kill -0 $server 2>/dev/null || break
    grep -q "Traceback" "$S/serve-$w.log" && break  # a part of it died: no use waiting
    sleep 3
  done
  if [ $up = 1 ]; then
    sleep 5
    tool/playtest/run.sh --h2 8014 "$set" --times "$times" $more > "$S/$set-$w.log" 2>&1
    at=$(date -u +%H%M); cp "$S/$set-$w.log" "$S/$set-$w-$at.log"
    mv frontend/build/playtest_table "frontend/build/playtest_table-$at"; cp "$S/serve-$w.log" "frontend/build/playtest_table-$at/server.log"  # kept: the next run counts from 1 again
    echo "== $set $more on $w ($(git rev-parse --short HEAD))"
    sed -n '/^Lost taps:/,/^[^ L]/p' "$S/$set-$w.log" | grep '^  '; grep -E "^[a-z_0-9]+ #|FAULT" "$S/$set-$w.log" | cut -c1-260
  else
    echo "== $w: the server did not come up"; tail -5 "$S/serve-$w.log"
  fi
  kill -TERM $server 2>/dev/null; wait $server 2>/dev/null
  sleep 3
done
