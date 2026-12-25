#!/bin/bash
# FRIENDS_DIR=... SET=<settings json> NAMES=Host,Friend,... open.sh <evening> <port> <app port> <server port> <trials json> <plan file or empty> <checkout>
S=${FRIENDS_DIR:?a folder of your own, outside the repo}; T=$(cd "$(dirname "$0")" && pwd); mkdir -p "$S/$1"; cd "$T"
EXTRA=${EXTRA:-}
export LENGTHS='{"card_look_seconds":30,"night_wave_seconds":30,"night_doppelganger_window_seconds":20,"discussion_seconds":300,"voting_seconds":120,"disconnect_grace_seconds":25'"$EXTRA}"
export SETTINGS=$SET
[ -n "$6" ] && export PLAN=$T/plans/$6
export TRIALS="$5" SALT=${1}a NPM_ROOT=$(npm root -g)
[ -n "$MUTED" ] && export MUTED; export SOUNDS=$7/frontend/assets/sounds/board
exec node table.cjs $2 http://127.0.0.1:$3 http://127.0.0.1:$4 $S/$1 $NAMES
