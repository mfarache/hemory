#!/bin/sh
# Builds the release binary to target/release/hemory. Needs Blood 0.0.24 and Clang 16+.
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
if ! command -v blood >/dev/null; then
	echo "error: Blood is not installed. See https://blood-lang.org" >&2
	exit 1
fi
mkdir -p target/release
[ -d .blood/pkgs ] || blood pkg fetch
blood build pkg/hemory -o target/release/hemory --release
