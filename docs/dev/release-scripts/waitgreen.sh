# waits until a sha is green (exit 0); red or cancelled: says so, exit 1
for i in $(seq 120); do r=$(bash $(dirname "$0")/state.sh $1 2>/dev/null); [ "$r" = "[]" ] && { echo "green"; date -u +%T; exit 0; }; case "$r" in *failure*|*cancelled*|*timed_out*) echo "RED: $r"; date -u +%T; exit 1;; esac; sleep 15; done; echo "not done: $r"; exit 1
