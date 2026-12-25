# args: release-branch tip, then PRs: waits for the joined check, then merges in turn; a red stops it
t=$1; shift; S=$(cd "$(dirname "$0")"; pwd)
bash $S/waitgreen.sh $t || exit 1
bash $S/mergewhen.sh "$@"
