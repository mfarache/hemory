#!/bin/sh
# Under load from 10 agents, kills the daemon with SIGKILL again and again, and checks that every
# save the client was told had succeeded is on disk exactly once. Also starts 20 clients at once
# and checks that exactly one daemon ends up running.
# Build first: scripts/build.sh
set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd)
BIN="${HEMORY_BIN:-$ROOT/target/release/hemory}"
if [ ! -x "$BIN" ]; then
	echo "error: $BIN not found. Run scripts/build.sh first." >&2
	exit 1
fi
command -v jq >/dev/null || {
	echo "error: jq is needed by this test" >&2
	exit 1
}
D=$(mktemp -d)
cleanup() {
	HEMORY_HOME="$D/home" "$BIN" stop >/dev/null 2>&1 || true
	rm -rf "$D"
}
trap cleanup EXIT
export HEMORY_HOME="$D/home"
mkdir -p "$D/repo" "$D/confirmed"
cd "$D/repo"
git init -q
git remote add origin git@github.com:acme/crash-test.git

daemons() { ps eww -ax -o command= | grep -F "hemory daemon" | grep -F "HEMORY_HOME=$D/home" | grep -vc grep || true; }

echo "== start race: 20 clients at once"
i=0
while [ "$i" -lt 20 ]; do
	"$BIN" status --json >/dev/null 2>&1 &
	i=$((i + 1))
done
wait
sleep 0.3
COUNT=$(daemons)
if [ "$COUNT" != "1" ]; then
	echo "FAIL: expected 1 daemon after a 20-client start race, found $COUNT" >&2
	exit 1
fi
echo "ok: one daemon is running"

echo "== 10 writers and readers, daemon killed with SIGKILL every 150 ms"
worker() {
	w="$1"
	i=1
	while [ "$i" -le 40 ]; do
		if out=$("$BIN" remember "worker $w item $i about topic$((i % 7))" --why "crash test" --kind fact --json 2>/dev/null); then
			id=$(printf '%s' "$out" | jq -r '.entry.id // empty')
			if [ -n "$id" ]; then
				printf '%s\n' "$id" >>"$D/confirmed/w$w.txt"
			fi
		fi
		"$BIN" recall "topic$((i % 7))" >/dev/null 2>&1 || true
		i=$((i + 1))
	done
}
w=1
while [ "$w" -le 10 ]; do
	worker "$w" &
	w=$((w + 1))
done
k=0
while [ "$k" -lt 12 ]; do
	sleep 0.15
	pid=$("$BIN" status --json 2>/dev/null | jq -r '.daemon_pid // empty' || true)
	if [ -n "$pid" ]; then
		kill -9 "$pid" 2>/dev/null || true
	fi
	k=$((k + 1))
done
wait

echo "== verify"
"$BIN" status --json >/dev/null || true
sleep 0.2
CONFIRMED=$(cat "$D"/confirmed/*.txt 2>/dev/null | wc -l | tr -d ' ')
UNIQUE=$(cat "$D"/confirmed/*.txt 2>/dev/null | sort -u | wc -l | tr -d ' ')
if [ "$CONFIRMED" != "$UNIQUE" ]; then
	echo "FAIL: $CONFIRMED confirmed saves but $UNIQUE distinct ids: an id was handed out twice" >&2
	exit 1
fi
MISSING=0
DUPLICATED=0
for id in $(sort -u "$D"/confirmed/*.txt 2>/dev/null); do
	n=$(grep -c "\"id\":\"$id\"" "$D/home/log.jsonl" || true)
	if [ "$n" -eq 0 ]; then
		MISSING=$((MISSING + 1))
	elif [ "$n" -gt 1 ]; then
		DUPLICATED=$((DUPLICATED + 1))
	fi
done
ENTRIES=$("$BIN" status --json | jq -r '.entries')
DAMAGED=$("$BIN" status --json | jq -r '.damaged_lines')
echo "confirmed saves: $CONFIRMED (all ids distinct)"
echo "memories in the daemon now: $ENTRIES"
echo "damaged lines skipped: $DAMAGED"
if [ "$MISSING" != "0" ] || [ "$DUPLICATED" != "0" ]; then
	echo "FAIL: $MISSING confirmed saves missing from the log, $DUPLICATED duplicated" >&2
	exit 1
fi
if [ "$ENTRIES" -lt "$CONFIRMED" ]; then
	echo "FAIL: daemon reports $ENTRIES memories, fewer than the $CONFIRMED confirmed saves" >&2
	exit 1
fi
if [ "$DAMAGED" != "0" ]; then
	echo "FAIL: $DAMAGED damaged log lines after restarts (an unfinished tail should be dropped quietly)" >&2
	exit 1
fi
echo "ok: every confirmed save survived exactly once"
