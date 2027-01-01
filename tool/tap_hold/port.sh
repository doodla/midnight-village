# Sourced by run.sh: sets api_port, the backend's port. TAP_HOLD_PORT, else 18777 while no
# other check has it (the web build names the port, so the cached one is reused), else a free
# one. The lock is held from the choice until this shell ends: a port only looked at is still
# free to a second check started in the same second, which then played on the first one's
# server and lost it when that one ended.
free() { uv run --quiet --no-project python -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
taken() { uv run --quiet --no-project python -c 'import socket, sys; s = socket.socket(); sys.exit(s.connect_ex(("127.0.0.1", int(sys.argv[1]))) != 0)' "$1"; }
api_port=${TAP_HOLD_PORT:-}
if [ -z "$api_port" ]; then
  api_port=18777
  exec 8> "${TMPDIR:-/tmp}/midnight_village_tap_hold_$api_port.lock"
  if ! flock -n 8 || taken "$api_port"; then
    exec 8>&-
    api_port=$(free)
  fi
fi
