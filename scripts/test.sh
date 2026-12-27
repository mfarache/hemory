#!/bin/sh
# Checks the whole workspace and runs every test.
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
blood check
blood test
