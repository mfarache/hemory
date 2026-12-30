#!/bin/sh
# Runs HOL Blood Scanner with the project's accepted-findings baseline.
# Install: https://github.com/hashgraph-online/blood-scanner (binary goes in ~/.blood/bin)
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
blood-scanner scan . --baseline blood-scanner-baseline.toml --fail-on-severity high
