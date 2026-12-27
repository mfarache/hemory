#!/bin/sh
# Measures recall and saves over a running daemon at 1,000, 100,000 and 1,000,000 memories.
# Build first: scripts/build.sh
set -eu
cd "$(dirname "$0")/.."
BIN="${HEMORY_BIN:-target/release/hemory}"
if [ ! -x "$BIN" ]; then
	echo "error: $BIN not found. Run scripts/build.sh first." >&2
	exit 1
fi
if [ "$#" -gt 0 ]; then
	set -- "$@"
else
	set -- 1000 100000 1000000
fi
for n in "$@"; do
	echo "== $n memories"
	"$BIN" bench --entries "$n" --samples 200
done
