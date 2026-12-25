#!/bin/bash
# seat.sh <outdir> <port> <name>: writes the player's own command
S=${FRIENDS_DIR:?a folder of your own, outside the repo}; T=$(cd "$(dirname "$0")" && pwd)
tok=$(python3 -c "import json;print(json.load(open('$1/ref/tokens.json'))['$3'])")
mkdir -p $S/seat; f=$S/seat/$2-$3
printf '#!/bin/bash\nexec python3 -I %s/p.py %s %s %s "$@"\n' $T $2 $tok $3 > $f; chmod +x $f; echo $f
